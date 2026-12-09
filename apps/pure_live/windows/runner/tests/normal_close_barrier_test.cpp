#include "normal_close_barrier.h"
#include <commctrl.h>
#include <iostream>
#include <memory>
struct Host {
  HWND window = nullptr;
  std::unique_ptr<NormalCloseBarrier> barrier;
  NormalCloseBarrier::Token token;
  int requests = 0, raw_observed = 0, destroyed = 0, failures = 0;
  bool fail_destroy = false;
};
LRESULT CALLBACK Proc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
  auto* h=reinterpret_cast<Host*>(GetWindowLongPtrW(w,GWLP_USERDATA));
  if(m==WM_NCCREATE){h=static_cast<Host*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);SetWindowLongPtrW(w,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(h));}
  if(h && h->barrier && h->barrier->Handle(w,m,wp,lp))return 0;
  if(m==WM_DESTROY && h)h->destroyed++;
  return DefWindowProcW(w,m,wp,lp);
}
LRESULT CALLBACK Outer(HWND w,UINT m,WPARAM wp,LPARAM lp,UINT_PTR id,DWORD_PTR data){
 auto* h=reinterpret_cast<Host*>(data);
 if(m==WM_CLOSE)h->raw_observed++;
 if(m==WM_NCDESTROY)RemoveWindowSubclass(w,Outer,id);
 return DefSubclassProc(w,m,wp,lp);
}
void Create(Host& h){
 h.window=CreateWindowExW(0,L"PureLiveCloseBarrierTest",L"Owned hidden close test",WS_OVERLAPPED,0,0,64,64,nullptr,nullptr,GetModuleHandleW(nullptr),&h);
 h.barrier=std::make_unique<NormalCloseBarrier>(h.window,[&h](auto t){h.token=t;h.requests++;},[&h](){if(h.fail_destroy){SetLastError(ERROR_ACCESS_DENIED);return false;}return DestroyWindow(h.window)!=0;});
 SetWindowSubclass(h.window,Outer,1,reinterpret_cast<DWORD_PTR>(&h));
}
void Pump(){MSG m;while(PeekMessageW(&m,nullptr,0,0,PM_REMOVE)){TranslateMessage(&m);DispatchMessageW(&m);}}
int main(){
 WNDCLASSW c{};c.lpfnWndProc=Proc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"PureLiveCloseBarrierTest";RegisterClassW(&c);
 bool ok=true;
 Host pre;Create(pre);SendMessageW(pre.window,WM_CLOSE,0,0);ok &= !IsWindow(pre.window)&&pre.requests==0;
 Host a,b;Create(a);Create(b);ok &= a.barrier->Ready(a.barrier->generation())&&b.barrier->Ready(b.barrier->generation());
 SendMessageW(a.window,WM_CLOSE,0,0);auto first=a.token;
 ok &= IsWindow(a.window)&&a.requests==1&&a.raw_observed==1&&a.destroyed==0;
 SendMessageW(a.window,WM_CLOSE,0,0);SendMessageW(a.window,WM_SYSCOMMAND,SC_CLOSE,0);
 ok &= a.requests==1&&IsWindow(a.window)&&b.requests==0;
 ok &= !b.barrier->Release(first)&&a.barrier->Release(first);
 SendMessageW(a.window,WM_CLOSE,0,0);auto second=a.token;
 ok &= a.requests==2&&second.ticket!=first.ticket&&!a.barrier->Approve(first,{});
 a.fail_destroy=true;ok &= a.barrier->Approve(second,[&a](DWORD e){a.failures++;if(e!=ERROR_ACCESS_DENIED)a.failures+=100;});
 ok &= !a.barrier->Approve(second,{});Pump();ok &= IsWindow(a.window)&&a.failures==1;
 auto retry=a.barrier->Reserve(a.barrier->generation());ok &= retry.ticket!=second.ticket;
 a.fail_destroy=false;ok &= a.barrier->Approve(retry,[&a](DWORD){a.failures+=100;});Pump();ok &= !IsWindow(a.window)&&a.destroyed==1&&a.failures==1;
 SendMessageW(b.window,WM_QUERYENDSESSION,0,0);ok &= b.requests==0&&IsWindow(b.window);
 DestroyWindow(b.window);ok &= !IsWindow(b.window)&&!b.barrier->Release({b.barrier->generation(),1});
 std::cout<<"raw_close_outer_required_observer_hold_cancel_repeated_stale_approve_retry_isolation="<<ok<<std::endl;
 return ok?0:10;
}
