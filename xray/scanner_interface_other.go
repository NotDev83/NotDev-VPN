//go:build !windows && !linux

package xray

import (
	"context"
	"errors"
)

func defaultScannerPhysicalInterface() (scannerPhysicalInterface, error) {
	return scannerPhysicalInterface{}, errors.New("physical-interface-bound V2Ray probes are supported only on Windows")
}

func resolveScannerAddress(context.Context, string, scannerPhysicalInterface) (string, error) {
	return "", errors.New("physical DNS resolution for V2Ray probes is supported only on Windows")
}
