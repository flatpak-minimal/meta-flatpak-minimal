#
# Copyright (c) 2026 Contributors of meta-flatpak-minimal
#
# SPDX-License-Identifier: MIT
#
# The layer's base runtime and SDK (recipes-graphics/flatpak-platform). Their
# branch is the oe-core release whose ABI they carry.
#
# Inherited by the recipes and classes that build on this runtime: the
# runtime and SDK images, and the Flutter engine, homescreen and app classes.
# The generic flatpak classes do not name a runtime.

FLATPAK_PLATFORM_ID = "org.flatpak_minimal.Platform"
FLATPAK_PLATFORM_SDK_ID = "org.flatpak_minimal.Sdk"
FLATPAK_PLATFORM_BRANCH ??= "${@(d.getVar('LAYERSERIES_CORENAMES') or 'unknown').split()[0]}"
FLATPAK_PLATFORM_PACKAGE = "flatpak-platform-runtime"
