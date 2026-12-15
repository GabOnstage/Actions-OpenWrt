#!/bin/bash
# DIR-853 A3 (ramips / mt7621), OpenWrt 25.12.6
# Minimal image: the device's default packages + LuCI (same as the official
# 25.12.6 image), plus a few extras. Selecting a package is enough: its
# DEPENDS (libcares, libcurl, libev, libiperf3, luci-base, ...) are added
# automatically by the build system.

echo 'CONFIG_TARGET_ramips=y' >> "$BUILD_ROOT/.config"
echo 'CONFIG_TARGET_ramips_mt7621=y' >> "$BUILD_ROOT/.config"
echo 'CONFIG_TARGET_ramips_mt7621_DEVICE_dlink_dir-853-a3=y' >> "$BUILD_ROOT/.config"

echo 'CONFIG_PACKAGE_luci=y' >> "$BUILD_ROOT/.config"
echo 'CONFIG_PACKAGE_luci-ssl=y' >> "$BUILD_ROOT/.config"

# Extra tools
echo 'CONFIG_PACKAGE_https-dns-proxy=y' >> "$BUILD_ROOT/.config"
echo 'CONFIG_PACKAGE_luci-app-https-dns-proxy=y' >> "$BUILD_ROOT/.config"
echo 'CONFIG_PACKAGE_iperf3=y' >> "$BUILD_ROOT/.config"
