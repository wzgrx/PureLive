// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2026 Predidit.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#include "mailbox_swap_chain.h"

#include <iostream>
#include <new>

MailboxSwapChain::~MailboxSwapChain() {
  ReleaseSlots();
}

HRESULT MailboxSwapChain::Create(ID3D11Device* device,
                                  int32_t width,
                                  int32_t height,
                                  std::unique_ptr<MailboxSwapChain>* out) {
  if (!device || !out) return E_INVALIDARG;

  std::unique_ptr<MailboxSwapChain> p(new (std::nothrow) MailboxSwapChain());
  if (!p) return E_OUTOFMEMORY;

  p->device_ = device;
  p->width_ = (width > 0) ? width : 1;
  p->height_ = (height > 0) ? height : 1;

  {
    Microsoft::WRL::ComPtr<ID3D11DeviceContext> ctx;
    device->GetImmediateContext(&ctx);
    const HRESULT hr2 = ctx.As(&p->context4_);
    if (FAILED(hr2)) {
      std::cout << "media_kit: MailboxSwapChain: ID3D11DeviceContext4 not available "
                   "(hr=0x" << std::hex << hr2 << std::dec << ")" << std::endl;
      return hr2;
    }
  }

  const HRESULT hr = p->AllocateSlots();
  if (FAILED(hr)) {
    return hr;
  }

  *out = std::move(p);
  return S_OK;
}

HRESULT MailboxSwapChain::SignalFence(ID3D11Fence* fence, uint64_t value) {
#if defined(MEDIA_KIT_VIDEO_TESTING)
  if (signal_hook_) return signal_hook_(context4_.Get(), fence, value);
#endif
  return context4_->Signal(fence, value);
}

uint64_t MailboxSwapChain::CompletedValue(ID3D11Fence* fence) {
#if defined(MEDIA_KIT_VIDEO_TESTING)
  if (completion_hook_) return completion_hook_(fence);
#endif
  return fence->GetCompletedValue();
}

bool MailboxSwapChain::IsDeviceLostError(HRESULT hr) {
  return hr == DXGI_ERROR_DEVICE_REMOVED || hr == DXGI_ERROR_DEVICE_RESET ||
         hr == DXGI_ERROR_DEVICE_HUNG ||
         hr == DXGI_ERROR_DRIVER_INTERNAL_ERROR;
}

void MailboxSwapChain::Fail(HRESULT reason) {
  if (SUCCEEDED(reason)) reason = E_FAIL;
  HRESULT expected = S_OK;
  if (failure_.compare_exchange_strong(expected, reason,
                                      std::memory_order_acq_rel,
                                      std::memory_order_acquire)) {
    // One safe diagnostic per mailbox, without driver paths or stream data.
    const HRESULT device_reason = device_ ? device_->GetDeviceRemovedReason() : E_FAIL;
    std::cout << "media_kit: MailboxSwapChain: submission failed (hr=0x"
              << std::hex << static_cast<uint32_t>(reason)
              << ", device=0x" << static_cast<uint32_t>(device_reason)
              << std::dec << ")" << std::endl;
  }
}

bool MailboxSwapChain::ProducerCommit() {
  if (HasFailed()) return false;
  bool promoted = false;
  auto& ws = slots_[write_slot_];
  const uint64_t next_value = ws.fence_value + 1;
  const HRESULT signal = SignalFence(ws.fence.Get(), next_value);
  if (FAILED(signal)) {
    Fail(signal);
    return false;
  }
  ws.fence_value = next_value;

  // This runs one full render-cycle after the *previous* Signal was enqueued.
  // By then the D3D11 runtime has had ample opportunity to submit the prior
  // command buffer to the GPU, so GetCompletedValue() is far more likely to
  // have advanced than it would be inside ConsumerAcquire (which can be
  // called microseconds after the Signal).  The check is non-blocking: if
  // the fence isn't done yet, we simply leave latest_completed_slot_ as-is
  // and try again next frame.
  //
  // On success we do a combined promotion CAS on mailbox_state_:
  //   (has_pending=1, pending=P, completed=C, free=F)
  //   → (has_pending=0, extra=C, completed=P, free=F)
  // then store latest_completed_slot_ = P with release ordering so that
  // ConsumerAcquire's acquire load cannot observe P before mailbox_state_
  // reflects P in the 'completed' role (i.e., protected from the producer).
  {
    uint32_t snap = mailbox_state_.load(std::memory_order_acquire);
    if (snap & (1u << 6)) {  // has_pending
      const int pend = static_cast<int>((snap >> 4) & 0x3u);
      const int comp = static_cast<int>((snap >> 2) & 0x3u);
      const int fr   = static_cast<int>( snap        & 0x3u);
      const auto completed = CompletedValue(slots_[pend].fence.Get());
      // D3D11 fences share D3D12 semantics: UINT64_MAX means device removal.
      if (completed == UINT64_MAX) {
        Fail(DXGI_ERROR_DEVICE_REMOVED);
        return false;
      }
      if (completed >= slots_[pend].fence_value) {
        const uint32_t snap_desired =
            (static_cast<uint32_t>(comp) << 4) |
            (static_cast<uint32_t>(pend) << 2) |
            static_cast<uint32_t>(fr);
        if (mailbox_state_.compare_exchange_strong(
                snap, snap_desired,
                std::memory_order_acq_rel,
                std::memory_order_relaxed)) {
          latest_completed_slot_.store(pend, std::memory_order_release);
          promoted = true;
        }
        // CAS failure means no concurrent writer exists (ProducerCommit is
        // called from a single producer thread); the only way it can fail is
        // if mailbox_state_ was already has_pending=0, which means nothing
        // to promote.  Either way, leave latest_completed_slot_ untouched.
      }
    }
  }

  // Desired state:
  //   has_pending = 1
  //   pending     = write_slot_          (new latest frame)
  //   completed   = old completed_slot   (unchanged)
  //   free        = old pending_or_extra (recycled: was old pending or extra_free)
  //
  // new write_slot_ (producer-private) = old free_slot.
  uint32_t expected = mailbox_state_.load(std::memory_order_relaxed);
  while (true) {
    const int old_free      = static_cast<int>( expected        & 0x3u);
    const int old_completed = static_cast<int>((expected >> 2)  & 0x3u);
    const int old_poe       = static_cast<int>((expected >> 4)  & 0x3u);
    const uint32_t desired =
        (1u << 6) |
        (static_cast<uint32_t>(write_slot_)   << 4) |
        (static_cast<uint32_t>(old_completed) << 2) |
        static_cast<uint32_t>(old_poe);
    if (mailbox_state_.compare_exchange_weak(
            expected, desired,
            std::memory_order_release,
            std::memory_order_relaxed)) {
      write_slot_ = old_free;
      break;
    }
  }
  return promoted;
}

HANDLE MailboxSwapChain::ConsumerAcquire() {
  if (HasFailed()) return nullptr;
  // Always return the most recently fence-confirmed frame.
  // Advancement is handled exclusively by ProducerCommit (called one full
  // render-cycle after each Signal, where fence completion is far more
  // likely).
  return slots_[latest_completed_slot_.load(std::memory_order_acquire)]
      .shared_handle;
}

HRESULT MailboxSwapChain::Resize(int32_t width, int32_t height) {
  if (HasFailed()) return FailureReason();
  // Build all slots before retiring a valid mailbox. An allocation failure
  // must not leave ProducerCommit with a null texture or fence.
  MailboxSwapChain replacement;
  replacement.device_ = device_;
  replacement.context4_ = context4_;
  replacement.width_ = (width > 0) ? width : 1;
  replacement.height_ = (height > 0) ? height : 1;
  const HRESULT hr = replacement.AllocateSlots();
  if (FAILED(hr)) {
    const HRESULT device_reason =
        device_ ? device_->GetDeviceRemovedReason() : S_OK;
    if (IsDeviceLostError(hr) || FAILED(device_reason)) {
      Fail(FAILED(device_reason) ? device_reason : hr);
    }
    return hr;
  }

  ReleaseSlots();
  for (int i = 0; i < 4; ++i) {
    slots_[i] = std::move(replacement.slots_[i]);
  }
  width_ = replacement.width_;
  height_ = replacement.height_;
  mailbox_state_.store(57u, std::memory_order_release);
  latest_completed_slot_.store(2, std::memory_order_release);
  write_slot_ = 0;
  return S_OK;
}

HRESULT MailboxSwapChain::AllocateSlots() {
  Microsoft::WRL::ComPtr<ID3D11Device5> device5;
  {
    const HRESULT hr =
        device_->QueryInterface(__uuidof(ID3D11Device5), (void**)&device5);
    if (FAILED(hr)) {
      std::cout << "media_kit: MailboxSwapChain: ID3D11Device5 not available "
                   "(hr=0x" << std::hex << hr << std::dec << ")" << std::endl;
      return hr;
    }
  }

  D3D11_TEXTURE2D_DESC desc = {};
  desc.Width = static_cast<UINT>(width_);
  desc.Height = static_cast<UINT>(height_);
  desc.MipLevels = 1;
  desc.ArraySize = 1;
  desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
  desc.SampleDesc.Count = 1;
  desc.SampleDesc.Quality = 0;
  desc.Usage = D3D11_USAGE_DEFAULT;
  desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
  desc.CPUAccessFlags = 0;
  desc.MiscFlags = D3D11_RESOURCE_MISC_SHARED;

  for (int i = 0; i < 4; ++i) {
    HRESULT hr = device_->CreateTexture2D(&desc, nullptr, &slots_[i].texture);
    if (FAILED(hr)) {
      std::cout << "media_kit: MailboxSwapChain: CreateTexture2D slot " << i
                << " failed (hr=0x" << std::hex << hr << std::dec << ")"
                << std::endl;
      return hr;
    }

    Microsoft::WRL::ComPtr<IDXGIResource> resource;
    hr = slots_[i].texture.As(&resource);
    if (FAILED(hr)) {
      std::cout << "media_kit: MailboxSwapChain: As<IDXGIResource> slot " << i
                << " failed (hr=0x" << std::hex << hr << std::dec << ")"
                << std::endl;
      return hr;
    }

    hr = resource->GetSharedHandle(&slots_[i].shared_handle);
    if (FAILED(hr)) {
      std::cout << "media_kit: MailboxSwapChain: GetSharedHandle slot " << i
                << " failed (hr=0x" << std::hex << hr << std::dec << ")"
                << std::endl;
      return hr;
    }

    hr = device5->CreateFence(0, D3D11_FENCE_FLAG_NONE,
                              __uuidof(ID3D11Fence),
                              (void**)&slots_[i].fence);
    if (FAILED(hr)) {
      std::cout << "media_kit: MailboxSwapChain: CreateFence slot " << i
                << " failed (hr=0x" << std::hex << hr << std::dec << ")"
                << std::endl;
      return hr;
    }
    slots_[i].fence_value = 0;
  }

  return S_OK;
}

void MailboxSwapChain::ReleaseSlots() {
  for (auto& slot : slots_) {
    slot.texture.Reset();
    slot.shared_handle = nullptr;
    slot.fence.Reset();
    slot.fence_value = 0;
  }
}
