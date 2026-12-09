#include "normal_close_barrier.h"
#include "window_c.h"
#include "window_manager_c.h"
#include "event_request_c.h"
#include <iostream>
#include <memory>
struct Host{HWND w=nullptr;std::unique_ptr<NormalCloseBarrier>b;int requested=0,native_close=0,cancelable=0;};
using CanCancel=decltype(&native_event_request_is_cancelable);
CanCancel can_cancel=nullptr;
void Observe(const native_window_event_t* event,void* data){auto*h=static_cast<Host*>(data);if(event->type==NATIVE_WINDOW_EVENT_TYPE_CLOSE_REQUESTED){h->native_close++;if(can_cancel(event->data.close_requested.request))h->cancelable++;}}
LRESULT CALLBACK Proc(HWND w,UINT m,WPARAM wp,LPARAM lp){auto*h=reinterpret_cast<Host*>(GetWindowLongPtrW(w,GWLP_USERDATA));if(m==WM_NCCREATE){h=static_cast<Host*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);SetWindowLongPtrW(w,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(h));}if(h&&h->b&&h->b->Handle(w,m,wp,lp))return 0;return DefWindowProcW(w,m,wp,lp);}
int wmain(int argc,wchar_t**argv){
 if(argc<2||argc>3)return 30;
 HMODULE dll=LoadLibraryExW(argv[1],nullptr,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);if(!dll)return 31;
 auto create=reinterpret_cast<decltype(&native_window_create_with_native_window)>(GetProcAddress(dll,"native_window_create_with_native_window"));
 auto add=reinterpret_cast<decltype(&native_window_manager_add_listener)>(GetProcAddress(dll,"native_window_manager_add_listener"));
 auto remove=reinterpret_cast<decltype(&native_window_manager_remove_listener)>(GetProcAddress(dll,"native_window_manager_remove_listener"));
 auto add_window=reinterpret_cast<decltype(&native_window_add_listener)>(GetProcAddress(dll,"native_window_add_listener"));
 auto remove_window=reinterpret_cast<decltype(&native_window_remove_listener)>(GetProcAddress(dll,"native_window_remove_listener"));
 auto free_window=reinterpret_cast<decltype(&native_window_free)>(GetProcAddress(dll,"native_window_free"));
 can_cancel=reinterpret_cast<CanCancel>(GetProcAddress(dll,"native_event_request_is_cancelable"));
 if(!create||!add||!remove||!add_window||!remove_window||!free_window||!can_cancel)return 32;
 WNDCLASSW c{};c.lpfnWndProc=Proc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"PureLiveActualNativeClose";RegisterClassW(&c);
 Host h;h.w=CreateWindowExW(0,c.lpszClassName,L"Owned hidden native stack",WS_OVERLAPPED,0,0,64,64,nullptr,nullptr,c.hInstance,&h);if(!h.w)return 33;
 auto window=create(h.w);if(!window)return 34;
 auto listener=add(Observe,&h,nullptr);
 native_listener_id_t window_listener{};
 if(argc==3)window_listener=add_window(window,Observe,&h,nullptr);
 h.b=std::make_unique<NormalCloseBarrier>(h.w,[&h](auto){h.requested++;},[&h](){return DestroyWindow(h.w)!=0;});h.b->Ready(h.b->generation());
 SendMessageW(h.w,WM_CLOSE,0,0);
 bool ok=IsWindow(h.w)&&h.requested==1;
 std::cout<<"actual_nativeapi_global_close_events="<<h.native_close<<" cancelable="<<h.cancelable<<" hwnd_survived="<<IsWindow(h.w)<<" runner_requests="<<h.requested<<std::endl;
 if(IsWindow(h.w))DestroyWindow(h.w);if(argc==3)remove_window(window,window_listener);remove(listener);free_window(window);
 return ok?0:10;
}
