#
# Copyright (c) 2026 Contributors of meta-flatpak-minimal
#
# SPDX-License-Identifier: MIT
#
# Package what a recipe installs as a flatpak app, alongside its normal
# packages.
#
#   inherit flatpak-app
#   FLATPAK_APP_ID = "org.example.App"
#   FLATPAK_APP_RUNTIME = "org.example.Platform"
#   FLATPAK_APP_RUNTIME_BRANCH = "1.0"
#   FLATPAK_APP_RUNTIME_PACKAGE = "example-platform-runtime"
#   FLATPAK_APP_FILES = "${datadir}/example"
#   FLATPAK_APP_COMMAND = "example-viewer --data=${datadir}/example"
#   FLATPAK_APP_FINISH_ARGS = "--socket=wayland --device=dri"
#
# After do_install, the paths in FLATPAK_APP_FILES (all under ${prefix}) are
# copied out of ${D} into the app's files/, which flatpak mounts at /app, so
# ${prefix}/X becomes /app/X. Paths in FLATPAK_APP_COMMAND and
# FLATPAK_APP_LIBDIRS are translated the same way. A symlink that points
# outside FLATPAK_APP_FILES is made absolute, so it resolves into the
# runtime's /usr.
#
# The app is committed as app/ID/ARCH/BRANCH (flatpak-repo.bbclass), deployed
# for publishing to ${DEPLOY_DIR}/flatpak/refs/<package arch>/${PN}/repo
# (flatpak-deploy.bbclass), and ships in ${PN}-flatpak under
# ${FLATPAK_BUNDLES_DIR}, in the form flatpak-bundle uses, so
# 'IMAGE_INSTALL += "${PN}-flatpak"' or BUNDLED_FLATPAKS installs it through
# flatpak-cross-install. ${PN}-flatpak depends on
# FLATPAK_APP_RUNTIME_PACKAGE, which carries the runtime the same way.
#
# FLATPAK_APP_COMMAND is a command line run by /bin/sh from the runtime; a
# single word is used as the app's command directly.
# FLATPAK_APP_FINISH_ARGS takes flatpak-builder finish-args: --share,
# --socket, --device, --allow, --filesystem, --persist (and their negations),
# --env, --talk-name, --own-name, --see-name and their --system- forms.
# FLATPAK_APP_LIBDIRS are added to the app's linker cache, which finds
# libraries by soname. A library opened by a bare file name that is not its
# soname (dlopen("libfoo.so")) is only found through LD_LIBRARY_PATH: list its
# directory in FLATPAK_APP_LD_LIBRARY_PATH, which the launcher exports.
#
# FLATPAK_APP_EXTENSIONS names extensions (flatpak-extension-image) the app
# runs with. For each ID:
#
#   FLATPAK_APP_EXTENSION_VERSION[ID]    branch of the extension to mount
#   FLATPAK_APP_EXTENSION_DIRECTORY[ID]  where, relative to /app
#   FLATPAK_APP_EXTENSION_PACKAGE[ID]    package carrying it, which
#                                        ${PN}-flatpak depends on
#   FLATPAK_APP_EXTENSION_PATHS[ID]      ${prefix} paths the extension holds
#
# The app's metadata declares the extension point, so flatpak installs the
# extension with the app and mounts it at /app/DIRECTORY with its lib/ on
# the linker path. A symlink in the app pointing into one of the extension's
# paths, ${prefix}/X, is pointed at /app/DIRECTORY/X instead of the runtime.
#
# FLATPAK_APP_BUNDLED_LIBS lists the sonames of libraries the app needs and
# the runtime does not have. Each is copied from the first directory of
# FLATPAK_APP_BUNDLED_LIBS_DIRS that has it (the recipe sysroot's libdirs by
# default) into FLATPAK_APP_BUNDLED_LIBDIR, which must be in FLATPAK_APP_FILES
# and in FLATPAK_APP_LIBDIRS or FLATPAK_APP_LD_LIBRARY_PATH, and is left out
# of the shlibs the recipe's packages provide.
#
# FLATPAK_APP_RUNTIME_IMAGE names the flatpak-runtime-image the runtime is
# built from, and FLATPAK_APP_EXTENSION_IMAGE[ID] the flatpak-extension-image
# of each extension. With them set, do_flatpak_app_check_libs fails the build
# when a soname an ELF file of the app needs is in neither the app, the
# runtime nor the extensions. With the generic multiconfig in BBMULTICONFIG,
# devices may get the runtime built there, so a soname from the runtime must
# be in both builds of it.

inherit flatpak-repo flatpak-deploy

FLATPAK_APP_ID ??= ""
FLATPAK_APP_BRANCH ??= "stable"
FLATPAK_APP_RUNTIME ??= ""
FLATPAK_APP_RUNTIME_BRANCH ??= ""
FLATPAK_APP_RUNTIME_PACKAGE ??= ""
FLATPAK_APP_FILES ??= ""
FLATPAK_APP_COMMAND ??= ""
FLATPAK_APP_FINISH_ARGS ??= ""
FLATPAK_APP_LIBDIRS ??= ""
FLATPAK_APP_LD_LIBRARY_PATH ??= ""
FLATPAK_APP_EXTENSIONS ??= ""
FLATPAK_APP_BUNDLED_LIBS ??= ""
FLATPAK_APP_BUNDLED_LIBDIR ??= ""
FLATPAK_APP_BUNDLED_LIBS_DIRS ??= "${STAGING_LIBDIR} ${STAGING_BASELIBDIR}"
FLATPAK_APP_RUNTIME_IMAGE ??= ""
FLATPAK_REMOTE ??= "${FLATPAK_BUILD_REMOTE}"

FLATPAK_APP_REF = "app/${FLATPAK_APP_ID}/${FLATPAK_ARCH}/${FLATPAK_APP_BRANCH}"
FLATPAK_APP_PACKAGE = "${PN}-flatpak"
# The wrapper FLATPAK_APP_COMMAND runs through, in /app/bin.
FLATPAK_APP_LAUNCHER = "vfpk-launch"

PACKAGES =+ "${FLATPAK_APP_PACKAGE}"
FILES:${FLATPAK_APP_PACKAGE} = "\
    ${FLATPAK_BUNDLES_DIR}/repos/${FLATPAK_APP_PACKAGE} \
    ${FLATPAK_BUNDLES_DIR}/${FLATPAK_APP_PACKAGE}.refs \
    ${FLATPAK_BUNDLES_DIR}/${FLATPAK_APP_PACKAGE}.meta \
"
RDEPENDS:${FLATPAK_APP_PACKAGE} = "${FLATPAK_APP_RUNTIME_PACKAGE} \
    ${@' '.join(d.getVarFlag('FLATPAK_APP_EXTENSION_PACKAGE', e) or '' for e in (d.getVar('FLATPAK_APP_EXTENSIONS') or '').split())}"

python () {
    import re

    if not d.getVar('FLATPAK_ARCH'):
        raise bb.parse.SkipRecipe("flatpak has no arch for TARGET_ARCH %s" % d.getVar('TARGET_ARCH'))
    if not d.getVar('FLATPAK_REMOTE'):
        raise bb.parse.SkipRecipe("set FLATPAK_BUILD_REMOTE to the remote refs built here install under")
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]*', d.getVar('FLATPAK_REMOTE')):
        bb.fatal("FLATPAK_REMOTE '%s' is not a remote name" % d.getVar('FLATPAK_REMOTE'))
    for var in ('FLATPAK_APP_ID', 'FLATPAK_APP_RUNTIME'):
        if not re.fullmatch(d.getVar('FLATPAK_ID_RE'), d.getVar(var) or ''):
            bb.fatal("%s '%s' is not a flatpak ID (reverse DNS, three parts or more)" % (var, d.getVar(var)))
    for var in ('FLATPAK_APP_BRANCH', 'FLATPAK_APP_RUNTIME_BRANCH'):
        if not re.fullmatch(d.getVar('FLATPAK_BRANCH_RE'), d.getVar(var) or ''):
            bb.fatal("%s '%s' is not a flatpak branch" % (var, d.getVar(var)))
    if not d.getVar('FLATPAK_APP_RUNTIME_PACKAGE'):
        bb.fatal("FLATPAK_APP_RUNTIME_PACKAGE must name the package carrying the runtime")
    command = d.getVar('FLATPAK_APP_COMMAND') or ''
    if not command.strip() or '\n' in command:
        bb.fatal("FLATPAK_APP_COMMAND must be a one-line command")
    prefix = d.getVar('prefix')
    for path in (d.getVar('FLATPAK_APP_FILES') or '').split() + (d.getVar('FLATPAK_APP_LIBDIRS') or '').split() + \
                (d.getVar('FLATPAK_APP_LD_LIBRARY_PATH') or '').split():
        if not path.startswith(prefix + '/') or '..' in path.split('/'):
            bb.fatal("'%s' is not under ${prefix} (%s)" % (path, prefix))
    if not d.getVar('FLATPAK_APP_FILES'):
        bb.fatal("FLATPAK_APP_FILES is empty")
    for ext in (d.getVar('FLATPAK_APP_EXTENSIONS') or '').split():
        if not re.fullmatch(d.getVar('FLATPAK_ID_RE'), ext):
            bb.fatal("FLATPAK_APP_EXTENSIONS: '%s' is not a flatpak ID" % ext)
        if not re.fullmatch(d.getVar('FLATPAK_BRANCH_RE'), d.getVarFlag('FLATPAK_APP_EXTENSION_VERSION', ext) or ''):
            bb.fatal("FLATPAK_APP_EXTENSION_VERSION[%s] is not a flatpak branch" % ext)
        directory = d.getVarFlag('FLATPAK_APP_EXTENSION_DIRECTORY', ext) or ''
        if not re.fullmatch(r'[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*', directory) or \
                any(part in ('.', '..') for part in directory.split('/')):
            bb.fatal("FLATPAK_APP_EXTENSION_DIRECTORY[%s] must be a relative path under /app" % ext)
        if not d.getVarFlag('FLATPAK_APP_EXTENSION_PACKAGE', ext):
            bb.fatal("FLATPAK_APP_EXTENSION_PACKAGE[%s] must name the package carrying it" % ext)
        for path in (d.getVarFlag('FLATPAK_APP_EXTENSION_PATHS', ext) or '').split():
            if not path.startswith(prefix + '/') or '..' in path.split('/'):
                bb.fatal("FLATPAK_APP_EXTENSION_PATHS[%s]: '%s' is not under ${prefix} (%s)" % (ext, path, prefix))
        for flag in ('VERSION', 'DIRECTORY', 'PATHS'):
            d.appendVarFlag('do_install', 'vardeps', ' FLATPAK_APP_EXTENSION_%s[%s]' % (flag, ext))
    libdir = d.getVar('FLATPAK_APP_BUNDLED_LIBDIR')
    if d.getVar('FLATPAK_APP_BUNDLED_LIBS'):
        if not libdir:
            bb.fatal("FLATPAK_APP_BUNDLED_LIBS needs FLATPAK_APP_BUNDLED_LIBDIR")
        if not any(libdir == r or libdir.startswith(r + '/') for r in d.getVar('FLATPAK_APP_FILES').split()):
            bb.fatal("FLATPAK_APP_BUNDLED_LIBDIR '%s' is not in FLATPAK_APP_FILES" % libdir)
        if libdir not in (d.getVar('FLATPAK_APP_LIBDIRS') or '').split() + \
                (d.getVar('FLATPAK_APP_LD_LIBRARY_PATH') or '').split():
            bb.fatal("FLATPAK_APP_BUNDLED_LIBDIR '%s' is in neither FLATPAK_APP_LIBDIRS nor "
                     "FLATPAK_APP_LD_LIBRARY_PATH" % libdir)
    if d.getVar('FLATPAK_APP_RUNTIME_IMAGE'):
        images = [d.getVar('FLATPAK_APP_RUNTIME_IMAGE')]
        for ext in (d.getVar('FLATPAK_APP_EXTENSIONS') or '').split():
            if not d.getVarFlag('FLATPAK_APP_EXTENSION_IMAGE', ext):
                bb.fatal("FLATPAK_APP_EXTENSION_IMAGE[%s] must name the image the extension is built from" % ext)
            images.append(d.getVarFlag('FLATPAK_APP_EXTENSION_IMAGE', ext))
        for image in images:
            d.appendVarFlag('do_flatpak_app_check_libs', 'depends', ' %s:do_deploy_flatpak' % image)
        mc = flatpak_app_generic_multiconfig(d)
        if mc:
            d.appendVarFlag('do_flatpak_app_check_libs', 'mcdepends', ' mc:%s:%s:%s:do_deploy_flatpak'
                            % (d.getVar('BB_CURRENT_MC'), mc, images[0]))
        bb.build.addtask('do_flatpak_app_check_libs', 'do_build', 'do_packagedata', d)
    flatpak_repo_check_signing(d)
}

def flatpak_app_generic_multiconfig(d):
    """The generic multiconfig, when this build has it."""
    mc = d.getVar('FLATPAK_GENERIC_MULTICONFIG')
    if mc and mc != d.getVar('BB_CURRENT_MC') and mc in (d.getVar('BBMULTICONFIG') or '').split():
        return mc
    return ''

def flatpak_app_path(d, path):
    """The path an installed ${prefix} path has in the sandbox."""
    return '/app' + path[len(d.getVar('prefix')):]

python flatpak_app_bundle_libs () {
    import shutil

    libdir = d.getVar('D') + d.getVar('FLATPAK_APP_BUNDLED_LIBDIR')
    for soname in (d.getVar('FLATPAK_APP_BUNDLED_LIBS') or '').split():
        src = next((os.path.join(dir, soname) for dir in d.getVar('FLATPAK_APP_BUNDLED_LIBS_DIRS').split()
                    if os.path.exists(os.path.join(dir, soname))), None)
        if not src:
            bb.fatal("FLATPAK_APP_BUNDLED_LIBS: %s is not in the recipe sysroot; add what provides it to DEPENDS" % soname)
        real = os.path.realpath(src)
        bb.utils.mkdirhier(libdir)
        dest = os.path.join(libdir, os.path.basename(real))
        shutil.copyfile(real, dest)
        os.chmod(dest, 0o755)
        if os.path.basename(real) != soname:
            link = os.path.join(libdir, soname)
            if os.path.lexists(link):
                os.unlink(link)
            os.symlink(os.path.basename(real), link)
}

# The bundled libraries are the sysroot's stripped copies, outside ${libdir}.
INSANE_SKIP:${PN}:append = "${@' libdir already-stripped' if d.getVar('FLATPAK_APP_BUNDLED_LIBS') else ''}"
# Keep the bundled copies out of shlibs, or packages that need these sonames
# would depend on the app instead of the library's own package.
PRIVATE_LIBS:append = " ${FLATPAK_APP_BUNDLED_LIBS}"

python flatpak_app_commit () {
    import re
    import shutil

    dest = d.getVar('D')
    prefix = d.getVar('prefix')
    work = os.path.join(d.getVar('WORKDIR'), 'flatpak-app')
    tree = os.path.join(work, 'tree')
    repo = os.path.join(work, 'repo')
    bb.utils.remove(work, recurse=True)
    files = os.path.join(tree, 'files')
    bb.utils.mkdirhier(files)

    roots = (d.getVar('FLATPAK_APP_FILES') or '').split()
    for root in roots:
        src = dest + root
        if not os.path.isdir(src) and not os.path.isfile(src):
            bb.fatal("FLATPAK_APP_FILES: %s was not installed" % root)
        target = os.path.join(files, root[len(prefix) + 1:])
        bb.utils.mkdirhier(os.path.dirname(target))
        if os.path.isdir(src):
            shutil.copytree(src, target, symlinks=True)
        else:
            shutil.copy2(src, target, follow_symlinks=False)

    extensions = (d.getVar('FLATPAK_APP_EXTENSIONS') or '').split()
    # ${prefix} path an extension holds -> where it appears in the sandbox.
    ext_paths = {}
    for ext in extensions:
        directory = d.getVarFlag('FLATPAK_APP_EXTENSION_DIRECTORY', ext)
        for path in (d.getVarFlag('FLATPAK_APP_EXTENSION_PATHS', ext) or '').split():
            ext_paths[path] = '/app/%s%s' % (directory, path[len(prefix):])

    # A symlink into the rest of ${prefix} has nothing to point at under
    # /app; pointed at /usr, it finds the runtime's copy, or at the
    # extension's mount point, the extension's.
    def inside(path):
        return any(path == r or path.startswith(r + '/') for r in roots)
    def sandbox_target(path):
        for src, dest in ext_paths.items():
            if path == src or path.startswith(src + '/'):
                return dest + path[len(src):]
        return path
    for top, dirs, names in os.walk(files):
        for name in dirs + names:
            link = os.path.join(top, name)
            if not os.path.islink(link):
                continue
            installed = prefix + '/' + os.path.relpath(link, files)
            target = os.path.normpath(os.path.join(os.path.dirname(installed), os.readlink(link)))
            if not inside(target):
                target = sandbox_target(target)
                os.unlink(link)
                os.symlink(target, link)
                bb.note("%s now points to %s" % (installed, target))

    command = d.getVar('FLATPAK_APP_COMMAND').strip()
    for path in sorted(roots, key=len, reverse=True):
        command = re.sub(r'(?<![^\s=])%s(?=/|\s|$)' % re.escape(path), flatpak_app_path(d, path), command)
    ld_path = ':'.join(flatpak_app_path(d, p) for p in (d.getVar('FLATPAK_APP_LD_LIBRARY_PATH') or '').split())
    if len(command.split()) > 1 or ld_path:
        launcher = os.path.join(files, 'bin', d.getVar('FLATPAK_APP_LAUNCHER'))
        bb.utils.mkdirhier(os.path.dirname(launcher))
        with open(launcher, 'w') as f:
            f.write('#!/bin/sh\n')
            if ld_path:
                f.write('export LD_LIBRARY_PATH=%s${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}\n' % ld_path)
            f.write('exec %s "$@"\n' % command)
        os.chmod(launcher, 0o755)
        command = d.getVar('FLATPAK_APP_LAUNCHER')

    libdirs = [flatpak_app_path(d, p) for p in (d.getVar('FLATPAK_APP_LIBDIRS') or '').split()]
    if libdirs:
        # flatpak includes /app/etc/ld.so.conf in the sandbox's linker cache.
        bb.utils.mkdirhier(os.path.join(files, 'etc'))
        with open(os.path.join(files, 'etc', 'ld.so.conf'), 'w') as f:
            f.write('\n'.join(libdirs) + '\n')

    runtime = '%s/%s/%s' % (d.getVar('FLATPAK_APP_RUNTIME'), d.getVar('FLATPAK_ARCH'),
                            d.getVar('FLATPAK_APP_RUNTIME_BRANCH'))
    with open(os.path.join(tree, 'metadata'), 'w') as f:
        f.write('[Application]\nname=%s\nruntime=%s\ncommand=%s\n'
                % (d.getVar('FLATPAK_APP_ID'), runtime, command))
        f.write(flatpak_repo_finish_args(d, d.getVar('FLATPAK_APP_FINISH_ARGS') or ''))
        for ext in extensions:
            directory = d.getVarFlag('FLATPAK_APP_EXTENSION_DIRECTORY', ext)
            # /app is read-only in the sandbox: the mount point must exist,
            # and anything the app has there would be hidden.
            mount = os.path.join(files, directory)
            if os.path.lexists(mount) and (not os.path.isdir(mount) or os.listdir(mount)):
                bb.fatal("FLATPAK_APP_EXTENSION_DIRECTORY[%s]: the app has files at /app/%s" % (ext, directory))
            bb.utils.mkdirhier(mount)
            f.write('\n[Extension %s]\ndirectory=%s\nversion=%s\nadd-ld-path=lib\n'
                    % (ext, directory, d.getVarFlag('FLATPAK_APP_EXTENSION_VERSION', ext)))

    ref = d.getVar('FLATPAK_APP_REF')
    commit = flatpak_repo_commit(d, repo, ref, tree, '%s %s' % (d.getVar('PN'), d.getVar('PV')))
    bb.note("Committed %s as %s" % (ref, commit))

    package = d.getVar('FLATPAK_APP_PACKAGE')
    bundles = dest + d.getVar('FLATPAK_BUNDLES_DIR')
    bb.utils.mkdirhier(os.path.join(bundles, 'repos'))
    shutil.copytree(repo, os.path.join(bundles, 'repos', package), symlinks=True)
    with open(os.path.join(bundles, package + '.refs'), 'w') as f:
        f.write('%s %s\n' % (ref, commit))
    with open(os.path.join(bundles, package + '.meta'), 'w') as f:
        f.write('kind=repo\npath=repos/%s\nremote=%s\nallow_no_origin=0\n'
                % (package, d.getVar('FLATPAK_REMOTE')))
    bb.utils.remove(work, recurse=True)
}
do_install[postfuncs] += "flatpak_app_bundle_libs flatpak_app_commit"
do_install[vardeps] += "FLATPAK_APP_ID FLATPAK_APP_BRANCH FLATPAK_APP_RUNTIME FLATPAK_APP_RUNTIME_BRANCH \
    FLATPAK_APP_FILES FLATPAK_APP_COMMAND FLATPAK_APP_FINISH_ARGS FLATPAK_APP_LIBDIRS \
    FLATPAK_APP_LD_LIBRARY_PATH FLATPAK_APP_EXTENSIONS FLATPAK_REMOTE \
    FLATPAK_APP_BUNDLED_LIBS FLATPAK_APP_BUNDLED_LIBDIR FLATPAK_APP_BUNDLED_LIBS_DIRS \
    FLATPAK_GPGID"
do_install[vardepsexclude] += "FLATPAK_GPGHOME"

python do_deploy_flatpak () {
    import shutil
    src = os.path.join(d.getVar('D') + d.getVar('FLATPAK_BUNDLES_DIR'), 'repos', d.getVar('FLATPAK_APP_PACKAGE'))
    shutil.copytree(src, os.path.join(d.getVar('FLATPAK_DEPLOYDIR'), 'repo'), symlinks=True)
}
do_deploy_flatpak[cleandirs] = "${FLATPAK_DEPLOYDIR}"
addtask deploy_flatpak after do_install before do_build

# Reads the app's sonames from pkgdata, so an app restored from sstate is
# checked without being built again.
python do_flatpak_app_check_libs () {
    import re
    import oe.package
    import oe.packagedata

    def sonames(value):
        # rpmdeps' form: libfoo.so.1()(64bit), libc.so.6(GLIBC_2.34)(64bit)
        names = (token.split('(')[0] for token in (value or '').split())
        return {name for name in names if re.fullmatch(r'[^/]+\.so(\.[^/]*)?', name)}

    def deployed(arch, image):
        path = os.path.join(d.getVar('FLATPAK_DEPLOY_REFS_DIR'), arch, image, 'sonames')
        if not os.path.isfile(path):
            bb.fatal("%s deployed no soname list at %s" % (image, path))
        with open(path) as f:
            return set(f.read().split())

    images = [d.getVar('FLATPAK_APP_RUNTIME_IMAGE')] + \
        [d.getVarFlag('FLATPAK_APP_EXTENSION_IMAGE', ext) for ext in (d.getVar('FLATPAK_APP_EXTENSIONS') or '').split()]
    arch = d.getVar('MACHINE_ARCH')
    available = deployed(arch, images[0])
    runtime = images[0]
    mc = flatpak_app_generic_multiconfig(d)
    if mc:
        available &= deployed(mc, images[0])
        runtime += ", in both %s and %s" % (arch, mc)
    for image in images[1:]:
        available |= deployed(arch, image)

    roots = [oe.package.file_translate(r) for r in d.getVar('FLATPAK_APP_FILES').split()]
    needed = {}
    for pkg in d.getVar('PACKAGES').split():
        if not oe.packagedata.has_subpkgdata(pkg, d):
            continue
        for key, value in oe.packagedata.read_subpkgdata_dict(pkg, d).items():
            kind, _, path = key.partition(':')
            if not any(path == r or path.startswith(r + '/') for r in roots):
                continue
            if kind == 'FILERPROVIDES':
                available |= sonames(value)
            elif kind == 'FILERDEPENDS':
                for name in sonames(value):
                    needed.setdefault(name, set()).add(oe.package.file_reverse_translate(path))
    missing = sorted(set(needed) - available)
    if missing:
        bb.fatal("the app needs libraries that are in neither the app, its runtime (%s) nor its extensions; "
                 "add them to FLATPAK_APP_BUNDLED_LIBS:\n%s" % (runtime,
                 '\n'.join('%s, needed by %s' % (name, ' '.join(sorted(needed[name]))) for name in missing)))
}
do_flatpak_app_check_libs[vardeps] += "FLATPAK_APP_RUNTIME_IMAGE FLATPAK_APP_EXTENSION_IMAGE FLATPAK_APP_FILES \
    flatpak_app_generic_multiconfig"
