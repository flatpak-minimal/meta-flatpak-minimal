#
# Copyright (c) 2026 Contributors of meta-flatpak-minimal
#
# SPDX-License-Identifier: MIT
#
SUMMARY = "Flutter Remote Manager"
DESCRIPTION = "Flutter app that installs, updates and launches the device's \
               flatpaks through flatpak_dart, packaged as a flatpak app on \
               org.flatpak_minimal.Platform."
HOMEPAGE = "https://github.com/flatpak-minimal/flutter_remote_manager"
BUGTRACKER = "https://github.com/flatpak-minimal/flutter_remote_manager/issues"
SECTION = "graphics"

LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://LICENSE;md5=89aea4e17d99a7cacdbeed46a0096b10"

# Tagged on pull request #1, not on main yet.
SRCREV = "2341b02ff6c90d578c3e9f9ef27eb00056fe0789"
SRC_URI = "git://github.com/flatpak-minimal/flutter_remote_manager.git;tag=v1.0.0-rc10;nobranch=1;protocol=https"

FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"
SRC_URI += "file://${FLATPAK_APP_ID}.png"

# clang-native for clang-format
DEPENDS += "\
    clang-native \
    flatpak \
    glib-2.0 \
    sqlite3 \
"

PUBSPEC_APPNAME = "flutter_remote_manager"
FLUTTER_APPLICATION_INSTALL_SUFFIX = "flutter-remote-manager"

REQUIRED_DISTRO_FEATURES += "polkit systemd"

inherit features_check flutter-app-native flatpak-flutter-app

FLATPAK_APP_ID = "org.flatpak_minimal.flatpak_dart.example.flutter_remote_manager"
# libflatpak stages downloads in /var/tmp for flatpak-system-helper.
FLATPAK_APP_FINISH_ARGS = "\
    --socket=wayland --device=dri --share=ipc --share=network \
    --socket=session-bus --socket=system-bus \
    --talk-name=org.freedesktop.Flatpak \
    --filesystem=/var/lib/flatpak:ro --filesystem=/var/tmp \
    --env=GIO_USE_PROXY_RESOLVER=dummy --env=IHS_LOG_LEVEL=info \
"

FLATPAK_APP_FILES = "\
    ${FLATPAK_FLUTTER_BUNDLE} \
    ${FLATPAK_APP_ICON} \
"
FLATPAK_APP_ICON = "${datadir}/icons/hicolor/128x128/apps/${FLATPAK_APP_ID}.png"

RDEPENDS:${PN}:append = " libsqlite3"
FLUTTER_NATIVE_USER_DEFINES = '{"sqlite3": {"source": "system", "name": "${libdir}/libsqlite3.so.0"}}'

# Vendored pub cache, see the catalog recipe.
FILESEXTRAPATHS:prepend := "${THISDIR}:"
SRC_URI += "file://flatpak-minimal-flutter-remote-manager-pubspec.lock"
require flatpak-minimal-flutter-remote-manager-pubcache.inc
inherit pub-cache
PUBSPEC_APP_DIR = "${S}/${FLUTTER_APPLICATION_PATH}"
PUBSPEC_LOCK_FILE = "flatpak-minimal-flutter-remote-manager-pubspec.lock"
# flutter-app-native does not map git packages
DEBUG_PREFIX_MAP += "-ffile-prefix-map=${PUB_CACHE}/git=${TARGET_DBGSRC_DIR}"
addtask seed_pub_cache after do_prepare_recipe_sysroot

# not in the base runtime
FLATPAK_APP_BUNDLED_LIBS = "\
    libacl.so.1 \
    libarchive.so.13 \
    libattr.so.1 \
    libbz2.so.1 \
    libcurl.so.4 \
    libflatpak.so.0 \
    libidn2.so.0 \
    libjson-glib-1.0.so.0 \
    liblzma.so.5 \
    libostree-1.so.1 \
    libpolkit-gobject-1.so.0 \
    libseccomp.so.2 \
    libsystemd.so.0 \
    libunistring.so.5 \
    libzstd.so.1 \
    ${FLATPAK_APP_OPENPGP_LIBS} \
"
FLATPAK_APP_OPENPGP_LIBS = "${@'libopenpgp_verify_sequoia.so.0' if d.getVar('FLATPAK_OPENPGP') == 'sequoia' else 'libassuan.so.9 libgpgme.so.45'}"
FLATPAK_APP_BUNDLED_LIBDIR = "${FLATPAK_FLUTTER_BUNDLE}/lib"

do_install:append() {
    install -Dm 0644 ${UNPACKDIR}/${FLATPAK_APP_ID}.png ${D}${FLATPAK_APP_ICON}

    install -d ${D}${FLATPAK_APP_BUNDLED_LIBDIR}
    for soname in ${FLATPAK_APP_BUNDLED_LIBS}; do
        src=""
        for dir in ${STAGING_LIBDIR} ${STAGING_BASELIBDIR}; do
            if [ -e "$dir/$soname" ]; then
                src="$dir/$soname"
                break
            fi
        done
        if [ -z "$src" ]; then
            bbfatal "FLATPAK_APP_BUNDLED_LIBS: $soname is not in the recipe sysroot"
        fi
        real=$(readlink -f "$src")
        install -m 0755 "$real" ${D}${FLATPAK_APP_BUNDLED_LIBDIR}/
        if [ "$(basename "$real")" != "$soname" ]; then
            ln -sf "$(basename "$real")" ${D}${FLATPAK_APP_BUNDLED_LIBDIR}/$soname
        fi
    done
}

FILES:${PN} += "${FLATPAK_APP_ICON}"
# Keep the bundled copies out of the rootfs shlib providers.
PRIVATE_LIBS:${PN} = "${FLATPAK_APP_BUNDLED_LIBS}"
INSANE_SKIP:${PN} += "libdir already-stripped"
