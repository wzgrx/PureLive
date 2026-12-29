package main

/*
#include <stdint.h>
typedef const char *pl_config;
*/
import "C"

import (
	"context"
	"errors"
	"fmt"
	"net/netip"
	"sync"
	"unicode/utf8"
	"unsafe"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing/common/json"
)

var (
	mu     sync.Mutex
	active *box.Box
)

func validate(opts option.Options) error {
	if len(opts.Inbounds) == 0 || len(opts.Services) != 0 {
		return errors.New("expected loopback mixed inbounds and no services")
	}
	for _, inbound := range opts.Inbounds {
		mixed, ok := inbound.Options.(*option.HTTPMixedInboundOptions)
		if inbound.Type != "mixed" || !ok || mixed == nil || mixed.SetSystemProxy ||
			mixed.Listen == nil || !netip.Addr(*mixed.Listen).IsLoopback() {
			return errors.New("only loopback mixed listeners are supported")
		}
	}
	for _, ep := range opts.Endpoints {
		wg, ok := ep.Options.(*option.WireGuardEndpointOptions)
		if ep.Type != "wireguard" || !ok || wg == nil || wg.System || wg.ListenPort != 0 || len(wg.Peers) == 0 {
			return errors.New("expected a userspace WireGuard client with peers and no listen port")
		}
	}
	if exp := opts.Experimental; exp != nil {
		if exp.Debug != nil || exp.V2RayAPI != nil {
			return errors.New("unexpected experimental listener")
		}
		if api := exp.ClashAPI; api != nil {
			addr, err := netip.ParseAddrPort(api.ExternalController)
			if err != nil || !addr.Addr().IsLoopback() {
				return errors.New("expected loopback Clash controller")
			}
		}
	}
	return nil
}

func stopLocked() {
	if active != nil {
		previous := active
		active = nil
		_ = previous.Close()
	}
}

func writeMessage(buf *C.char, capacity C.int32_t, message string) {
	if buf == nil || capacity <= 0 {
		return
	}
	dest := unsafe.Slice((*byte)(unsafe.Pointer(buf)), int(capacity))
	n := copy(dest[:len(dest)-1], message)
	for n > 0 && !utf8.Valid(dest[:n]) {
		n--
	}
	dest[n] = 0
}

//export pl_box_start
func pl_box_start(config C.pl_config, buf *C.char, capacity C.int32_t) (result C.int32_t) {
	mu.Lock()
	defer mu.Unlock()
	defer func() {
		if v := recover(); v != nil {
			writeMessage(buf, capacity, fmt.Sprint(v))
			result = -4
		}
	}()
	stopLocked()
	writeMessage(buf, capacity, "")
	ctx := include.Context(context.Background())
	var opts option.Options
	if err := json.UnmarshalContext(ctx, []byte(C.GoString((*C.char)(config))), &opts); err != nil {
		writeMessage(buf, capacity, err.Error())
		return -1
	}
	if err := validate(opts); err != nil {
		writeMessage(buf, capacity, err.Error())
		return -1
	}
	instance, err := box.New(box.Options{Context: ctx, Options: opts})
	if err != nil {
		writeMessage(buf, capacity, err.Error())
		return -2
	}
	if err = instance.Start(); err != nil {
		writeMessage(buf, capacity, err.Error())
		return -3
	}
	active = instance
	return 0
}

//export pl_box_stop
func pl_box_stop() {
	mu.Lock()
	defer mu.Unlock()
	stopLocked()
}

//export pl_box_is_running
func pl_box_is_running() C.int32_t {
	mu.Lock()
	defer mu.Unlock()
	if active != nil {
		return 1
	}
	return 0
}

func main() {}
