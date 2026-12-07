//go:build darwin && cgo

package main

/*
#cgo CFLAGS: -fobjc-arc
#cgo LDFLAGS: -framework AppKit -framework WebKit
#include <stdlib.h>

void runApplication(const char *startURL);
*/
import "C"

import (
	"runtime"
	"unsafe"
)

const startURL = "https://hd.kinopoisk.ru/"

func init() {
	runtime.LockOSThread()
}

func main() {
	url := C.CString(startURL)
	defer C.free(unsafe.Pointer(url))
	C.runApplication(url)
}
