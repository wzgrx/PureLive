// Fault injection exercises the real production mailbox on a private WARP device.
// It does not remove a physical device or change display/driver preferences.
#include "mailbox_swap_chain.h"
#include <cstdint>
#include <cstring>
#include <iostream>
#include <memory>
#include <wrl.h>

#if !defined(MEDIA_KIT_VIDEO_TESTING)
#error Compile this test and mailbox_swap_chain.cc with MEDIA_KIT_VIDEO_TESTING.
#endif

namespace {
int signal_calls = 0;
HRESULT signal_error = E_FAIL;
HRESULT FailSignal(ID3D11DeviceContext4*, ID3D11Fence*, uint64_t) {
  ++signal_calls;
  return signal_error;
}
HRESULT RealSignal(ID3D11DeviceContext4* context, ID3D11Fence* fence, uint64_t value) {
  ++signal_calls;
  return context->Signal(fence, value);
}
uint64_t Pending(ID3D11Fence*) { return 0; }
uint64_t Removed(ID3D11Fence*) { return UINT64_MAX; }
uint64_t Complete(ID3D11Fence*) { return UINT64_MAX - 1; }
bool Check(bool value, const char* name) {
  if (!value) std::cerr << "FAILED: " << name << std::endl;
  return value;
}
bool Retained(ID3D11Device* device, HANDLE handle) {
  Microsoft::WRL::ComPtr<ID3D11Texture2D> texture;
  return SUCCEEDED(device->OpenSharedResource(handle, __uuidof(ID3D11Texture2D),
                                             reinterpret_cast<void**>(texture.GetAddressOf())));
}
}  // namespace

int main(int argc, char** argv) {
  if (argc != 2) return 30;
  Microsoft::WRL::ComPtr<ID3D11Device> device;
  Microsoft::WRL::ComPtr<ID3D11DeviceContext> context;
  if (FAILED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr,
      D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
      &device, nullptr, &context))) return 20;
  std::unique_ptr<MailboxSwapChain> mailbox;
  if (FAILED(MailboxSwapChain::Create(device.Get(), 64, 64, &mailbox))) return 21;
  const auto handle = mailbox->ReadHandleSnapshot();
  if (!handle) return 22;

  if (std::strcmp(argv[1], "signal") == 0 || std::strcmp(argv[1], "signal-removed") == 0) {
    signal_error = std::strcmp(argv[1], "signal-removed") == 0 ? DXGI_ERROR_DEVICE_REMOVED : E_FAIL;
    const auto state = mailbox->StateForTesting();
    const auto slot = mailbox->WriteSlotForTesting();
    const auto fence = mailbox->WriteFenceValueForTesting();
    mailbox->SetFenceHooksForTesting(FailSignal, Pending);
    if (!Check(!mailbox->ProducerCommit(), "failed Signal is not a rendered frame") ||
        !Check(mailbox->ConsumerAcquire() == nullptr, "failed Signal exposes no consumer descriptor") ||
        !Check(mailbox->ReadHandleSnapshot() == nullptr, "failed Signal exposes no seed descriptor") ||
        !Check(mailbox->StateForTesting() == state && mailbox->WriteSlotForTesting() == slot &&
               mailbox->WriteFenceValueForTesting() == fence, "failed Signal cannot advance mailbox state") ||
        !Check(Retained(device.Get(), handle), "published resources stay alive through retirement") ||
        !Check(FAILED(mailbox->Resize(128, 72)), "Resize cannot revive the failed device")) return 1;
    const auto calls = signal_calls;
    mailbox->SetFenceHooksForTesting(RealSignal, Complete);
    if (!Check(!mailbox->ProducerCommit() && signal_calls == calls,
               "sticky failure cannot submit again")) return 1;
  } else if (std::strcmp(argv[1], "sentinel") == 0) {
    mailbox->SetFenceHooksForTesting(RealSignal, Pending);
    mailbox->ProducerCommit();
    mailbox->SetFenceHooksForTesting(RealSignal, Removed);
    if (!Check(!mailbox->ProducerCommit(), "UINT64_MAX is device removal, not fence completion") ||
        !Check(mailbox->ConsumerAcquire() == nullptr && mailbox->ReadHandleSnapshot() == nullptr,
               "removed fence exposes no shared descriptor") ||
        !Check(Retained(device.Get(), handle), "removed notification does not free published resources")) return 1;
  } else if (std::strcmp(argv[1], "pending") == 0) {
    mailbox->SetFenceHooksForTesting(RealSignal, Pending);
    if (!Check(!mailbox->ProducerCommit() && !mailbox->ProducerCommit(), "pending fences remain pending") ||
        !Check(mailbox->ConsumerAcquire() == handle && mailbox->ReadHandleSnapshot() == handle,
               "normal pending preserves last completed frame")) return 1;
    mailbox->SetFenceHooksForTesting(RealSignal, Complete);
    if (!Check(mailbox->ProducerCommit() && mailbox->ConsumerAcquire() != nullptr,
               "normal completion can still publish")) return 1;
  } else {
    return 31;
  }
  std::cout << "mailbox_fault_contract_passed=" << argv[1] << std::endl;
  return 0;
}
