// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © Predidit.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#ifndef D3D11_RENDERER_H_
#define D3D11_RENDERER_H_

#include <Windows.h>
#include <d3d11.h>
#include <dxgi.h>
#include <dxgi1_2.h>
#include <wrl.h>

#include <atomic>
#include <cstdint>
#include <iostream>
#include <memory>
#include <string>

#include "mailbox_swap_chain.h"
#include "utils.h"

// Structured DXGI / display topology snapshot for diagnosing multi-GPU
// render-vs-display mismatches and Virtual Display Driver (VDD) setups.
// Contains hardware identifiers only (no URLs, secrets, or user paths).
struct D3D11AdapterDiagnostics {
  bool has_flutter_adapter = false;
  LUID flutter_luid{0, 0};
  LUID active_luid{0, 0};
  UINT vendor_id = 0;
  UINT device_id = 0;
  UINT adapter_flags = 0;
  bool is_software_adapter = false;
  bool is_remote_adapter = false;
  bool flutter_adapter_has_outputs = false;
  bool display_render_mismatch = false;
  bool vdd_suspected = false;
  int adapter_count = 0;
  int active_display_count = 0;
  std::string adapter_description;

  // Formats a sanitized single-line diagnostic summary (no secrets/URLs).
  std::string FormatSummary() const;

  // Pure helpers for sanitizing hardware descriptions and detecting VDD names.
  static std::string SanitizeHardwareName(const wchar_t* wide_name);
  static bool IsVirtualDisplayName(const std::string& name);
  static D3D11AdapterDiagnostics InspectAdapters(
      IDXGIAdapter* flutter_adapter,
      IDXGIAdapter* active_adapter = nullptr);
};

// D3D11Renderer creates a D3D11 device and owns a MailboxSwapChain that
// implements the lock-free triple-buffer mailbox between the libmpv rendering
// thread (producer) and Flutter's render thread (consumer).
//
// The device is handed to mpv through mpv_d3d11_init_params.  For every frame
// the plugin passes render_target() to mpv_render_context_render() as
// mpv_d3d11_fbo::tex and mpv submits its GPU work into it.  The plugin then
// calls ProducerCommit(), which (a) signals a fence on the submitted work,
// (b) non-blockingly checks the *previous* frame's fence and, if already
// GPU-complete, promotes it to latest_completed_slot_, and (c) atomically
// publishes write_slot_ as the new pending frame.  Flutter's
// GpuSurfaceTexture callback calls ConsumerAcquire() — a single acquire
// load of latest_completed_slot_ — to receive the DXGI shared HANDLE of
// the newest confirmed frame, with no copy, no flush, and no OS lock.
class D3D11Renderer {
 public:
  // Non-throwing factory safe under _HAS_EXCEPTIONS=0. Populates |out| on S_OK;
  // on failure populates optional |failure_stage| and |diagnostics_out| and
  // returns the failing HRESULT without throwing or aborting.
  static HRESULT Create(int32_t width,
                        int32_t height,
                        IDXGIAdapter* flutter_adapter,
                        std::unique_ptr<D3D11Renderer>* out,
                        std::string* failure_stage = nullptr,
                        D3D11AdapterDiagnostics* diagnostics_out = nullptr);

  int32_t width() const { return width_; }
  int32_t height() const { return height_; }
  // Query only cached state; the Flutter consumer never polls the GPU.
  bool HasFailed() const {
    return !mailbox_swap_chain_ || mailbox_swap_chain_->HasFailed();
  }
  HRESULT FailureReason() const {
    if (mailbox_swap_chain_ && mailbox_swap_chain_->HasFailed()) {
      return mailbox_swap_chain_->FailureReason();
    }
    return last_error_;
  }
  const D3D11AdapterDiagnostics& diagnostics() const { return diagnostics_; }

  // Polls D3D11 device removal state on producer error paths and transitions
  // the mailbox to sticky failure if the device has been removed/reset.
  bool CheckDeviceHealth(HRESULT* reason_out = nullptr);

  // Raw device pointer used by VideoOutput to populate mpv_d3d11_init_params.
  ID3D11Device* device() const { return d3d_11_device_.Get(); }

  // Mailbox slot the next frame must be rendered into, passed to mpv as
  // mpv_d3d11_fbo::tex.  Borrowed pointer, valid until the next
  // ProducerCommit() or SetSize().  Producer thread only.
  ID3D11Texture2D* render_target() const {
    return mailbox_swap_chain_ ? mailbox_swap_chain_->ProducerTexture()
                               : nullptr;
  }

  // |flutter_adapter| is the IDXGIAdapter* returned by
  // FlutterDesktopViewGetGraphicsAdapter.  When non-null the D3D11 device is
  // created on exactly that adapter so the plugin always shares the same GPU
  // as the Flutter compositor.  Pass nullptr to fall back to the legacy
  // heuristic (hardware default on Win10+, adapter 0 on older Windows).
  explicit D3D11Renderer(int32_t width, int32_t height,
                         IDXGIAdapter* flutter_adapter = nullptr);
  ~D3D11Renderer();

  // Recreates the mailbox slots at the new dimensions.
  // Must be called from the producer thread only.
  void SetSize(int32_t width, int32_t height);
  HRESULT SetSizeWithResult(int32_t width, int32_t height);

  // Called from the producer thread (mpv thread pool) after
  // mpv_render_context_render returns.  Signals the frame fence, then
  // non-blockingly attempts to promote the previous pending frame to
  // latest_completed_slot_, and finally publishes the new pending frame.
  bool ProducerCommit();

  // Called from the consumer thread (Flutter GpuSurfaceTexture callback).
  // Returns the DXGI shared HANDLE of the most recent fence-confirmed frame
  // via a single atomic load — no fence poll, no flush, no stall.
  HANDLE ConsumerAcquire();

  // Returns the DXGI shared HANDLE for the current read slot without
  // advancing mailbox state.  Used once during texture registration before
  // the consumer thread starts.
  HANDLE ReadHandleSnapshot() const;

 private:
  struct PrivateTag {};
  D3D11Renderer(int32_t width, int32_t height, PrivateTag);

  HRESULT Initialize(IDXGIAdapter* flutter_adapter, std::string* failure_stage);
  HRESULT CreateD3D11Device(IDXGIAdapter* flutter_adapter);
  HRESULT CreateMailbox();

  int32_t width_ = 1;
  int32_t height_ = 1;
  HRESULT last_error_ = S_OK;
  bool counted_instance_ = false;
  D3D11AdapterDiagnostics diagnostics_;

  Microsoft::WRL::ComPtr<ID3D11Device> d3d_11_device_;
  Microsoft::WRL::ComPtr<ID3D11DeviceContext> d3d_11_device_context_;

  std::unique_ptr<MailboxSwapChain> mailbox_swap_chain_;

  static std::atomic<int> instance_count_;
};

#endif  // D3D11_RENDERER_H_
