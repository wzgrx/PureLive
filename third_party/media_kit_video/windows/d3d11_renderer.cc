// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2026 Predidit.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#include "d3d11_renderer.h"

#include <algorithm>
#include <cctype>
#include <iostream>
#include <new>
#include <sstream>
#include <stdexcept>

#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "d3d11.lib")

namespace {

bool SameLuid(const LUID& a, const LUID& b) {
  return a.HighPart == b.HighPart && a.LowPart == b.LowPart;
}

bool HasNonZeroLuid(const LUID& luid) {
  return luid.HighPart != 0 || luid.LowPart != 0;
}

bool AdapterHasOutput(IDXGIAdapter* adapter) {
  if (!adapter) return false;
  Microsoft::WRL::ComPtr<IDXGIOutput> output;
  return adapter->EnumOutputs(0, &output) == S_OK && output != nullptr;
}

bool ReadAdapterIdentity(IDXGIAdapter* adapter,
                         LUID* luid,
                         UINT* vendor_id,
                         UINT* device_id,
                         UINT* flags,
                         std::string* description) {
  if (!adapter) return false;
  Microsoft::WRL::ComPtr<IDXGIAdapter1> adapter1;
  if (SUCCEEDED(adapter->QueryInterface(
          __uuidof(IDXGIAdapter1),
          reinterpret_cast<void**>(adapter1.GetAddressOf()))) &&
      adapter1) {
    DXGI_ADAPTER_DESC1 desc1{};
    if (SUCCEEDED(adapter1->GetDesc1(&desc1))) {
      if (luid) *luid = desc1.AdapterLuid;
      if (vendor_id) *vendor_id = desc1.VendorId;
      if (device_id) *device_id = desc1.DeviceId;
      if (flags) *flags = desc1.Flags;
      if (description) {
        *description =
            D3D11AdapterDiagnostics::SanitizeHardwareName(desc1.Description);
      }
      return true;
    }
  }
  DXGI_ADAPTER_DESC desc{};
  if (SUCCEEDED(adapter->GetDesc(&desc))) {
    if (luid) *luid = desc.AdapterLuid;
    if (vendor_id) *vendor_id = desc.VendorId;
    if (device_id) *device_id = desc.DeviceId;
    if (flags) *flags = 0;
    if (description) {
      *description =
          D3D11AdapterDiagnostics::SanitizeHardwareName(desc.Description);
    }
    return true;
  }
  return false;
}

}  // namespace

std::string D3D11AdapterDiagnostics::SanitizeHardwareName(
    const wchar_t* wide_name) {
  if (!wide_name || wide_name[0] == L'\0') return "";
  const int needed = ::WideCharToMultiByte(CP_UTF8, 0, wide_name, -1, nullptr,
                                           0, nullptr, nullptr);
  if (needed <= 1) return "";
  std::string utf8(static_cast<size_t>(needed - 1), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide_name, -1, utf8.data(), needed,
                        nullptr, nullptr);
  std::string clean;
  clean.reserve(std::min<size_t>(utf8.size(), 128));
  for (const char ch : utf8) {
    const unsigned char uch = static_cast<unsigned char>(ch);
    if (uch < 0x20u || uch == 0x7Fu) {
      clean.push_back(' ');
    } else if (ch == '"') {
      clean.push_back('\'');
    } else {
      clean.push_back(ch);
    }
    if (clean.size() >= 128) break;
  }
  while (!clean.empty() && clean.front() == ' ') clean.erase(clean.begin());
  while (!clean.empty() && clean.back() == ' ') clean.pop_back();
  return clean;
}

bool D3D11AdapterDiagnostics::IsVirtualDisplayName(const std::string& name) {
  if (name.empty()) return false;
  std::string lower;
  lower.reserve(name.size());
  for (const char ch : name) {
    lower.push_back(
        static_cast<char>(std::tolower(static_cast<unsigned char>(ch))));
  }
  static constexpr const char* kVirtualDisplayMarkers[] = {
      "virtual display",
      "virtualdisplay",
      "virtual monitor",
      "indirect display",
      "iddsample",
      "sudomaker",
      "parsec",
      "spacedesk",
      "amyuni",
      "luminoncore",
      "vdd",
  };
  for (const char* marker : kVirtualDisplayMarkers) {
    if (lower.find(marker) != std::string::npos) {
      return true;
    }
  }
  return false;
}

D3D11AdapterDiagnostics D3D11AdapterDiagnostics::InspectAdapters(
    IDXGIAdapter* flutter_adapter,
    IDXGIAdapter* active_adapter) {
  D3D11AdapterDiagnostics diag;
  diag.has_flutter_adapter = (flutter_adapter != nullptr);

  if (flutter_adapter) {
    ReadAdapterIdentity(flutter_adapter, &diag.flutter_luid, &diag.vendor_id,
                        &diag.device_id, &diag.adapter_flags,
                        &diag.adapter_description);
    diag.flutter_adapter_has_outputs = AdapterHasOutput(flutter_adapter);
  }
  if (active_adapter) {
    ReadAdapterIdentity(active_adapter, &diag.active_luid, &diag.vendor_id,
                        &diag.device_id, &diag.adapter_flags,
                        &diag.adapter_description);
  } else if (flutter_adapter) {
    diag.active_luid = diag.flutter_luid;
  }

  diag.is_software_adapter =
      ((diag.adapter_flags & DXGI_ADAPTER_FLAG_SOFTWARE) != 0) ||
      (diag.vendor_id == 0x1414u && diag.device_id == 0x008Cu);
  diag.is_remote_adapter =
      (diag.adapter_flags & DXGI_ADAPTER_FLAG_REMOTE) != 0;
  if (IsVirtualDisplayName(diag.adapter_description)) {
    diag.vdd_suspected = true;
  }

  bool any_other_adapter_has_outputs = false;
  Microsoft::WRL::ComPtr<IDXGIFactory1> factory;
  if (SUCCEEDED(::CreateDXGIFactory1(
          __uuidof(IDXGIFactory1),
          reinterpret_cast<void**>(factory.GetAddressOf()))) &&
      factory) {
    for (UINT i = 0; i < 16; ++i) {
      Microsoft::WRL::ComPtr<IDXGIAdapter1> enumerated;
      if (factory->EnumAdapters1(i, &enumerated) == DXGI_ERROR_NOT_FOUND ||
          !enumerated) {
        break;
      }
      ++diag.adapter_count;
      LUID enum_luid{0, 0};
      std::string enum_desc;
      ReadAdapterIdentity(enumerated.Get(), &enum_luid, nullptr, nullptr,
                          nullptr, &enum_desc);
      if (IsVirtualDisplayName(enum_desc)) {
        diag.vdd_suspected = true;
      }
      if (AdapterHasOutput(enumerated.Get())) {
        if (HasNonZeroLuid(diag.active_luid) &&
            !SameLuid(enum_luid, diag.active_luid)) {
          any_other_adapter_has_outputs = true;
        }
      }
    }
  }

  // Inspect active Windows display devices for indirect/virtual display drivers.
  for (DWORD dev = 0; dev < 32; ++dev) {
    DISPLAY_DEVICEW dd{};
    dd.cb = sizeof(dd);
    if (!::EnumDisplayDevicesW(nullptr, dev, &dd, 0)) {
      break;
    }
    if ((dd.StateFlags & DISPLAY_DEVICE_ACTIVE) == 0) {
      continue;
    }
    ++diag.active_display_count;
    const std::string display_name = SanitizeHardwareName(dd.DeviceString);
    if (IsVirtualDisplayName(display_name)) {
      diag.vdd_suspected = true;
    }
  }

  const bool active_has_outputs =
      active_adapter ? AdapterHasOutput(active_adapter)
                     : diag.flutter_adapter_has_outputs;
  const bool luid_differs =
      diag.has_flutter_adapter && HasNonZeroLuid(diag.flutter_luid) &&
      HasNonZeroLuid(diag.active_luid) &&
      !SameLuid(diag.flutter_luid, diag.active_luid);
  diag.display_render_mismatch =
      luid_differs || (!active_has_outputs && any_other_adapter_has_outputs);

  return diag;
}

std::string D3D11AdapterDiagnostics::FormatSummary() const {
  std::ostringstream out;
  out << "adapter=\"" << (adapter_description.empty() ? "unknown" : adapter_description)
      << "\" luid=0x" << std::hex << static_cast<uint32_t>(active_luid.HighPart)
      << ":0x" << static_cast<uint32_t>(active_luid.LowPart)
      << " vid=0x" << vendor_id << " did=0x" << device_id
      << " flags=0x" << adapter_flags << std::dec
      << " software=" << (is_software_adapter ? 1 : 0)
      << " remote=" << (is_remote_adapter ? 1 : 0)
      << " adapters=" << adapter_count
      << " displays=" << active_display_count
      << " flutter_adapter=" << (has_flutter_adapter ? 1 : 0)
      << " adapter_outputs=" << (flutter_adapter_has_outputs ? 1 : 0)
      << " display_render_mismatch=" << (display_render_mismatch ? 1 : 0)
      << " vdd_suspected=" << (vdd_suspected ? 1 : 0);
  return out.str();
}

std::atomic<int> D3D11Renderer::instance_count_{0};

D3D11Renderer::D3D11Renderer(int32_t width, int32_t height, PrivateTag)
    : width_((width > 0) ? width : 1), height_((height > 0) ? height : 1) {}

HRESULT D3D11Renderer::Create(int32_t width,
                              int32_t height,
                              IDXGIAdapter* flutter_adapter,
                              std::unique_ptr<D3D11Renderer>* out,
                              std::string* failure_stage,
                              D3D11AdapterDiagnostics* diagnostics_out) {
  if (!out) return E_INVALIDARG;
  out->reset();

  std::unique_ptr<D3D11Renderer> renderer(
      new (std::nothrow) D3D11Renderer(width, height, PrivateTag{}));
  if (!renderer) {
    if (failure_stage) *failure_stage = "Allocation";
    return E_OUTOFMEMORY;
  }

  const HRESULT hr = renderer->Initialize(flutter_adapter, failure_stage);
  if (diagnostics_out) {
    *diagnostics_out = renderer->diagnostics_;
  }
  if (FAILED(hr)) {
    return hr;
  }

  *out = std::move(renderer);
  return S_OK;
}

D3D11Renderer::D3D11Renderer(int32_t width, int32_t height,
                             IDXGIAdapter* flutter_adapter)
    : width_((width > 0) ? width : 1), height_((height > 0) ? height : 1) {
  std::string stage;
  const HRESULT hr = Initialize(flutter_adapter, &stage);
  if (FAILED(hr)) {
    throw std::runtime_error(stage == "CreateMailbox"
                                 ? "Unable to create mailbox swap chain."
                                 : "Unable to create Direct3D 11 device.");
  }
}

D3D11Renderer::~D3D11Renderer() {
  mailbox_swap_chain_.reset();
  d3d_11_device_context_.Reset();
  d3d_11_device_.Reset();
  if (counted_instance_) {
    instance_count_.fetch_sub(1, std::memory_order_relaxed);
  }
}

HRESULT D3D11Renderer::Initialize(IDXGIAdapter* flutter_adapter,
                                  std::string* failure_stage) {
  HRESULT hr = CreateD3D11Device(flutter_adapter);
  if (FAILED(hr)) {
    last_error_ = hr;
    if (failure_stage) *failure_stage = "D3D11CreateDevice";
    return hr;
  }
  hr = CreateMailbox();
  if (FAILED(hr)) {
    last_error_ = hr;
    if (failure_stage) *failure_stage = "CreateMailbox";
    d3d_11_device_context_.Reset();
    d3d_11_device_.Reset();
    return hr;
  }
  counted_instance_ = true;
  instance_count_.fetch_add(1, std::memory_order_relaxed);
  return S_OK;
}

bool D3D11Renderer::CheckDeviceHealth(HRESULT* reason_out) {
  if (!d3d_11_device_) {
    if (reason_out) *reason_out = FAILED(last_error_) ? last_error_ : E_FAIL;
    return false;
  }
  const HRESULT reason = d3d_11_device_->GetDeviceRemovedReason();
  if (reason_out) *reason_out = reason;
  if (FAILED(reason)) {
    last_error_ = reason;
    if (mailbox_swap_chain_) {
      mailbox_swap_chain_->MarkDeviceLost(reason);
    }
    return false;
  }
  return !HasFailed();
}

void D3D11Renderer::SetSize(int32_t width, int32_t height) {
  (void)SetSizeWithResult(width, height);
}

HRESULT D3D11Renderer::SetSizeWithResult(int32_t width, int32_t height) {
  if (width == width_ && height == height_) return S_OK;
  if (!mailbox_swap_chain_) return E_FAIL;

  const HRESULT hr = mailbox_swap_chain_->Resize(width, height);
  if (FAILED(hr)) {
    HRESULT device_reason = S_OK;
    if (d3d_11_device_) {
      device_reason = d3d_11_device_->GetDeviceRemovedReason();
      if (FAILED(device_reason)) {
        last_error_ = device_reason;
        mailbox_swap_chain_->MarkDeviceLost(device_reason);
      }
    }
    std::cout << "media_kit: D3D11Renderer: Mailbox resize failed (hr=0x"
              << std::hex << static_cast<uint32_t>(hr)
              << ", device=0x" << static_cast<uint32_t>(device_reason)
              << std::dec << ", " << diagnostics_.FormatSummary() << ")"
              << std::endl;
    return hr;
  }
  width_ = width;
  height_ = height;
  return S_OK;
}

bool D3D11Renderer::ProducerCommit() {
  if (mailbox_swap_chain_) {
    return mailbox_swap_chain_->ProducerCommit();
  }
  return false;
}

HANDLE D3D11Renderer::ConsumerAcquire() {
  if (mailbox_swap_chain_) {
    return mailbox_swap_chain_->ConsumerAcquire();
  }
  return nullptr;
}

HANDLE D3D11Renderer::ReadHandleSnapshot() const {
  if (mailbox_swap_chain_) {
    return mailbox_swap_chain_->ReadHandleSnapshot();
  }
  return nullptr;
}

HRESULT D3D11Renderer::CreateD3D11Device(IDXGIAdapter* flutter_adapter) {
  if (d3d_11_device_) return S_OK;

  const D3D_FEATURE_LEVEL feature_levels[] = {
      D3D_FEATURE_LEVEL_11_1,
      D3D_FEATURE_LEVEL_11_0,
      D3D_FEATURE_LEVEL_10_1,
      D3D_FEATURE_LEVEL_10_0,
      D3D_FEATURE_LEVEL_9_3,
  };

  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter(flutter_adapter);
  D3D_DRIVER_TYPE driver_type = D3D_DRIVER_TYPE_UNKNOWN;

  if (!adapter) {
    if (Utils::IsWindows10RTMOrGreater()) {
      driver_type = D3D_DRIVER_TYPE_HARDWARE;
    } else {
      Microsoft::WRL::ComPtr<IDXGIFactory> dxgi;
      ::CreateDXGIFactory(__uuidof(IDXGIFactory),
                          reinterpret_cast<void**>(dxgi.GetAddressOf()));
      if (dxgi) {
        dxgi->EnumAdapters(0, &adapter);
      }
    }
  } else {
    std::cout << "media_kit: D3D11Renderer: Using Flutter's DXGI adapter."
              << std::endl;
  }

  diagnostics_ =
      D3D11AdapterDiagnostics::InspectAdapters(flutter_adapter, adapter.Get());

  const HRESULT hr = ::D3D11CreateDevice(
      adapter.Get(), driver_type, nullptr,
      D3D11_CREATE_DEVICE_BGRA_SUPPORT,
      feature_levels, static_cast<UINT>(std::size(feature_levels)),
      D3D11_SDK_VERSION, d3d_11_device_.GetAddressOf(), nullptr,
      d3d_11_device_context_.GetAddressOf());

  if (FAILED(hr)) {
    std::cout << "media_kit: D3D11Renderer: D3D11CreateDevice failed (hr=0x"
              << std::hex << static_cast<uint32_t>(hr) << std::dec << ", "
              << diagnostics_.FormatSummary() << ")" << std::endl;
    return hr;
  }

  Microsoft::WRL::ComPtr<IDXGIDevice> dxgi_device;
  if (SUCCEEDED(d3d_11_device_->QueryInterface(
          __uuidof(IDXGIDevice),
          reinterpret_cast<void**>(dxgi_device.GetAddressOf()))) &&
      dxgi_device) {
    dxgi_device->SetGPUThreadPriority(5);
    Microsoft::WRL::ComPtr<IDXGIAdapter> active_adapter;
    if (SUCCEEDED(dxgi_device->GetAdapter(&active_adapter)) && active_adapter) {
      diagnostics_ = D3D11AdapterDiagnostics::InspectAdapters(
          flutter_adapter, active_adapter.Get());
    }
  }

  const auto level = d3d_11_device_->GetFeatureLevel();
  std::cout << "media_kit: D3D11Renderer: Direct3D Feature Level: "
            << (static_cast<unsigned>(level) >> 12) << "_"
            << ((static_cast<unsigned>(level) >> 8) & 0xfu) << " ("
            << diagnostics_.FormatSummary() << ")" << std::endl;

  return S_OK;
}

HRESULT D3D11Renderer::CreateMailbox() {
  const HRESULT hr = MailboxSwapChain::Create(d3d_11_device_.Get(), width_,
                                              height_, &mailbox_swap_chain_);
  if (FAILED(hr)) {
    std::cout << "media_kit: D3D11Renderer: MailboxSwapChain::Create failed "
                 "(hr=0x"
              << std::hex << static_cast<uint32_t>(hr) << std::dec << ", "
              << diagnostics_.FormatSummary() << ")" << std::endl;
    return hr;
  }
  return S_OK;
}
