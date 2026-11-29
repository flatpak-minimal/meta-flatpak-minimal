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

# The app, and the libraries bundled with it. zstd is BSD-3-Clause or
# GPL-2.0-only; this takes BSD-3-Clause.
# libopenpgp_verify_sequoia carries its Rust crates' licenses.
LICENSE = "${@flatpak_license(d, 'Apache-2.0 0BSD BSD-2-Clause BSD-3-Clause BSL-1.0 \
    LGPL-2.0-or-later LGPL-2.1-only LGPL-2.1-or-later MIT Unicode-3.0 Zlib bzip2-1.0.6 curl')}"
LIC_FILES_CHKSUM = "file://LICENSE;md5=89aea4e17d99a7cacdbeed46a0096b10"

# Tagged on pull request #1, not on main yet.
SRCREV = "2341b02ff6c90d578c3e9f9ef27eb00056fe0789"
SRC_URI = "git://github.com/flatpak-minimal/flutter_remote_manager.git;tag=v${PV};nobranch=1;protocol=https"

FILESEXTRAPATHS:prepend := "${THISDIR}/${BPN}:"
SRC_URI += "file://${FLATPAK_APP_ID}.png"

# clang-native for clang-format
DEPENDS += "\
    clang-native \
    flatpak \
    flatpak-app-curl \
    glib-2.0 \
    sqlite3 \
"

PUBSPEC_APPNAME = "flutter_remote_manager"
FLUTTER_APPLICATION_INSTALL_SUFFIX = "flutter-remote-manager"

REQUIRED_DISTRO_FEATURES += "polkit systemd"

# The app verifies pulls itself, and the sandbox has no gpg for GPGME.
python () {
    if d.getVar('FLATPAK_OPENPGP') != 'sequoia':
        raise bb.parse.SkipRecipe('needs FLATPAK_OPENPGP = "sequoia": the sandbox has no gpg to verify pulls with')
}

inherit features_check flutter-app-native flatpak-flutter-app

FLATPAK_APP_ID = "org.flatpak_minimal.flatpak_dart.example.flutter_remote_manager"
# libflatpak installs through flatpak-system-helper, which asks polkit, and
# stages downloads in /var/tmp for it.
FLATPAK_APP_FINISH_ARGS = "\
    --socket=wayland --device=dri --share=ipc --share=network \
    --talk-name=org.freedesktop.Flatpak \
    --system-talk-name=org.freedesktop.Flatpak.SystemHelper \
    --system-talk-name=org.freedesktop.PolicyKit1 \
    --filesystem=/var/lib/flatpak:ro --filesystem=/var/tmp \
    --env=GIO_USE_PROXY_RESOLVER=dummy \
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

# not in the base runtime; libcurl is flatpak-app-curl's, without libidn2
FLATPAK_APP_BUNDLED_LIBS_DIRS:prepend = "${STAGING_LIBDIR}/flatpak-app-curl "
FLATPAK_APP_BUNDLED_LIBS = "\
    libacl.so.1 \
    libarchive.so.13 \
    libattr.so.1 \
    libbz2.so.1 \
    libcurl.so.4 \
    libflatpak.so.0 \
    libjson-glib-1.0.so.0 \
    liblzma.so.5 \
    libopenpgp_verify_sequoia.so.0 \
    libostree-1.so.1 \
    libpolkit-gobject-1.so.0 \
    libseccomp.so.2 \
    libsystemd.so.0 \
    libzstd.so.1 \
"

do_install:append() {
    install -Dm 0644 ${UNPACKDIR}/${FLATPAK_APP_ID}.png ${D}${FLATPAK_APP_ICON}
}

FILES:${PN} += "${FLATPAK_APP_ICON}"
