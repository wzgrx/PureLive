#include "normal_close_barrier.h"
#include <commctrl.h>
#include <iostream>
#include <memory>
struct Host{HWND w=nullptr;std::unique_ptr<NormalCloseBarrier>b;int required=0,requested=0;};
LRESULT CALLBACK Proc(HWND w,UINT m,WPARAM wp,LPARAM lp){auto*h=reinterpret_cast<Host*>(GetWindowLongPtrW(w,GWLP_USERDATA));if(m==WM_NCCREATE){h=static_cast<Host*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);SetWindowLongPtrW(w,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(h));}if(h&&h->b&&h->b->Handle(w,m,wp,lp))return 0;return DefWindowProcW(w,m,wp,lp);}
LRESULT CALLBACK Required(HWND w,UINT m,WPARAM wp,LPARAM lp,UINT_PTR id,DWORD_PTR data){if(m==WM_CLOSE)reinterpret_cast<Host*>(data)->required++;if(m==WM_NCDESTROY)RemoveWindowSubclass(w,Required,id);return DefSubclassProc(w,m,wp,lp);}
int main(){WNDCLASSW c{};c.lpfnWndProc=Proc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"PureLiveRawCloseProbe";RegisterClassW(&c);Host h;h.w=CreateWindowExW(0,c.lpszClassName,L"Owned hidden probe",WS_OVERLAPPED,0,0,64,64,nullptr,nullptr,c.hInstance,&h);if(!h.w)return 20;h.b=std::make_unique<NormalCloseBarrier>(h.w,[&h](auto){h.requested++;},[&h](){return DestroyWindow(h.w)!=0;});h.b->Ready(h.b->generation());SetWindowSubclass(h.w,Required,1,reinterpret_cast<DWORD_PTR>(&h));SendMessageW(h.w,WM_CLOSE,0,0);bool ok=IsWindow(h.w)&&h.required==1&&h.requested==1;std::cout<<"raw_required_observed="<<h.required<<" hwnd_survived="<<IsWindow(h.w)<<" dart_handoff_requests="<<h.requested<<std::endl;if(IsWindow(h.w))DestroyWindow(h.w);return ok?0:10;}
