#include "d3d11_renderer.h"
#include "sw_dimensions.h"

#include <dxgi1_4.h>
#include <wrl.h>

#include <iostream>
#include <memory>
#include <string>

namespace {

bool Check(bool value, const char* name) {
  if (!value) {
    std::cerr << "FAILED: " << name << std::endl;
  }
  return value;
}

bool TestVirtualDisplayDetection() {
  return Check(D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "Virtual Display Driver (VDD)"),
               "detects VDD name") &&
         Check(D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "IddSampleDriver Device HDR"),
               "detects IddSampleDriver") &&
         Check(D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "SudoMaker Virtual Display Adapter"),
               "detects SudoMaker virtual display") &&
         Check(D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "Parsec Virtual Display Adapter"),
               "detects Parsec virtual display") &&
         Check(D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "spacedesk Graphics Adapter"),
               "detects spacedesk") &&
         Check(!D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "NVIDIA GeForce RTX 4070"),
               "does not false-positive on NVIDIA") &&
         Check(!D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "Intel(R) UHD Graphics 770"),
               "does not false-positive on Intel") &&
         Check(!D3D11AdapterDiagnostics::IsVirtualDisplayName(
                   "AMD Radeon RX 7800 XT"),
               "does not false-positive on AMD");
}

bool TestHardwareNameSanitization() {
  const std::string sanitized = D3D11AdapterDiagnostics::SanitizeHardwareName(
      L"  \"Virtual\"\r\nDisplay\tAdapter  ");
  return Check(sanitized == "'Virtual'  Display Adapter",
               "sanitizes quotes, newlines, tabs, and outer whitespace") &&
         Check(sanitized.find('\n') == std::string::npos &&
                   sanitized.find('"') == std::string::npos,
               "output is safe for single-line logs");
}

bool TestSoftwareDimensionClamping() {
  using media_kit_windows::ClampSoftwareVideoDimensions;

  const auto hd = ClampSoftwareVideoDimensions(1920, 1080);
  if (!Check(hd.first == 1920 && hd.second == 1080, "1080p unchanged")) {
    return false;
  }

  const auto uhd = ClampSoftwareVideoDimensions(3840, 2160);
  if (!Check(uhd.first == 1920 && uhd.second == 1080, "4K scales to 1080p")) {
    return false;
  }

  // Previously integer division `1080 / 1920 * 1080` collapsed width to 0!
  const auto vertical = ClampSoftwareVideoDimensions(1080, 1920);
  if (!Check(vertical.first == 608 && vertical.second == 1080,
             "vertical 1080x1920 preserves aspect without collapsing to 0")) {
    return false;
  }

  // Previously integer division `1000 / 2560 * 1920` collapsed height to 0!
  const auto ultrawide = ClampSoftwareVideoDimensions(2560, 1000);
  if (!Check(ultrawide.first == 1920 && ultrawide.second == 750,
             "ultrawide 2560x1000 preserves aspect without collapsing to 0")) {
    return false;
  }

  const auto extreme = ClampSoftwareVideoDimensions(10000, 10);
  if (!Check(extreme.first == 1920 && extreme.second >= 1,
             "extreme aspect clamps height >= 1")) {
    return false;
  }

  const auto invalid = ClampSoftwareVideoDimensions(0, 1080);
  return Check(invalid.first == 0 && invalid.second == 0,
               "non-positive dimensions return 0x0");
}

bool TestDeviceLostClassification() {
  return Check(MailboxSwapChain::IsDeviceLostError(DXGI_ERROR_DEVICE_REMOVED),
               "DXGI_ERROR_DEVICE_REMOVED is device lost") &&
         Check(MailboxSwapChain::IsDeviceLostError(DXGI_ERROR_DEVICE_RESET),
               "DXGI_ERROR_DEVICE_RESET is device lost") &&
         Check(MailboxSwapChain::IsDeviceLostError(DXGI_ERROR_DEVICE_HUNG),
               "DXGI_ERROR_DEVICE_HUNG is device lost") &&
         Check(MailboxSwapChain::IsDeviceLostError(
                   DXGI_ERROR_DRIVER_INTERNAL_ERROR),
               "DXGI_ERROR_DRIVER_INTERNAL_ERROR is device lost") &&
         Check(!MailboxSwapChain::IsDeviceLostError(E_INVALIDARG),
               "E_INVALIDARG is not device lost") &&
         Check(!MailboxSwapChain::IsDeviceLostError(E_OUTOFMEMORY),
               "E_OUTOFMEMORY is not device lost");
}

bool TestWarpCreateDiagnosticsAndHealth() {
  Microsoft::WRL::ComPtr<IDXGIFactory4> factory;
  if (FAILED(::CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) return false;
  Microsoft::WRL::ComPtr<IDXGIAdapter> warp_adapter;
  if (FAILED(factory->EnumWarpAdapter(IID_PPV_ARGS(&warp_adapter)))) {
    return false;
  }

  std::unique_ptr<D3D11Renderer> renderer;
  std::string failure_stage;
  D3D11AdapterDiagnostics diag;
  const HRESULT hr = D3D11Renderer::Create(
      64, 64, warp_adapter.Get(), &renderer, &failure_stage, &diag);
  if (!Check(SUCCEEDED(hr) && renderer != nullptr,
             "D3D11Renderer::Create succeeds on WARP without throwing")) {
    return false;
  }
  const std::string summary = renderer->diagnostics().FormatSummary();
  if (!Check(diag.has_flutter_adapter && diag.is_software_adapter,
             "WARP diagnostics identify flutter software adapter") ||
      !Check(summary.find("luid=0x") != std::string::npos &&
                 summary.find("vdd_suspected=") != std::string::npos &&
                 summary.find("display_render_mismatch=") != std::string::npos,
             "summary includes luid, vdd_suspected, and mismatch fields") ||
      !Check(summary.find('\n') == std::string::npos,
             "summary is single-line")) {
    return false;
  }
  HRESULT dev_hr = E_FAIL;
  if (!Check(renderer->CheckDeviceHealth(&dev_hr) && SUCCEEDED(dev_hr),
             "healthy WARP device passes CheckDeviceHealth")) {
    return false;
  }

  // Non-throwing failure when output pointer is null.
  const HRESULT null_out = D3D11Renderer::Create(64, 64, nullptr, nullptr);
  if (!Check(null_out == E_INVALIDARG,
             "null out-parameter fails cleanly with E_INVALIDARG")) {
    return false;
  }

  // Non-throwing resize failure on INT_MAX does not mark healthy device lost.
  const HRESULT bad_resize = renderer->SetSizeWithResult(INT_MAX, INT_MAX);
  return Check(FAILED(bad_resize), "INT_MAX resize fails") &&
         Check(!renderer->HasFailed(),
               "invalid-arg resize keeps healthy device alive");
}

}  // namespace

int main() {
  const bool ok = TestVirtualDisplayDetection() &&
                  TestHardwareNameSanitization() &&
                  TestSoftwareDimensionClamping() &&
                  TestDeviceLostClassification() &&
                  TestWarpCreateDiagnosticsAndHealth();
  std::cout << "d3d11_diagnostics_and_fallback_passed=" << ok << std::endl;
  return ok ? 0 : 1;
}
