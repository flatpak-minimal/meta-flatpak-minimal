#
# Copyright (c) 2026 Contributors of meta-flatpak-minimal
#
# SPDX-License-Identifier: MIT
#
# oe-core's curl, built again without libidn2 and libpsl, for flatpak apps
# that carry libcurl. libidn2 and its libunistring are GPL-2.0-or-later or
# LGPL-3.0, and libpsl links libidn2 by default. Without them curl does not
# convert non-ASCII host names and does not check cookie domains against the
# public suffix list.
#
# Only libcurl is kept, under ${libdir}/${BPN}, so it does not clash with
# curl's in a recipe sysroot. Apps copy it with FLATPAK_APP_BUNDLED_LIBS and
# FLATPAK_APP_BUNDLED_LIBS_DIRS.

def flatpak_app_curl_recipe(d):
    import glob
    for layer in d.getVar('BBPATH').split(':'):
        found = sorted(glob.glob(os.path.join(layer, 'recipes-support/curl/curl_*.bb')))
        if found:
            return found[-1]
    bb.fatal("no curl recipe in BBPATH")

FLATPAK_APP_CURL_RECIPE := "${@flatpak_app_curl_recipe(d)}"
require ${FLATPAK_APP_CURL_RECIPE}

SUMMARY = "libcurl without IDN and the public suffix list, for flatpak apps"
PV = "${@os.path.basename(d.getVar('FLATPAK_APP_CURL_RECIPE'))[5:-3]}"
BP = "curl-${PV}"
FILESEXTRAPATHS:prepend := "${@os.path.dirname(d.getVar('FLATPAK_APP_CURL_RECIPE'))}/curl:"

PACKAGECONFIG:remove = "libidn libpsl"
PTEST_ENABLED = "0"
BBCLASSEXTEND = ""
# curl's curl-config would land in the sysroot's crossscripts.
BINCONFIG_GLOB = "none"

do_install[postfuncs] += "flatpak_app_curl_keep_lib"
flatpak_app_curl_keep_lib () {
	mv ${D}${libdir} ${B}/libdir
	rm -rf ${D}
	install -d ${D}${libdir}/${BPN}
	mv ${B}/libdir/libcurl.so.* ${D}${libdir}/${BPN}/
	rm -rf ${B}/libdir
}

# Keep curl's own package the provider of libcurl.so.4.
PRIVATE_LIBS = "libcurl.so.4"
FILES:${PN} = "${libdir}/${BPN}"
