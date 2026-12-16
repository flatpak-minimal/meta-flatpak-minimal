#
# Copyright (c) 2026 Contributors of meta-flatpak-minimal
#
# SPDX-License-Identifier: MIT
#
# Merge the refs flatpak producers deployed under ${FLATPAK_DEPLOY_DIR}/refs
# into the publishable repository FLATPAK_PUBLISH_REPO. Shared by
# flatpak-repo-index (the repository devices update from) and
# flatpak-repo-index-dev (the one developers build against).

INHIBIT_DEFAULT_DEPS = "True"
PACKAGES = ""

inherit nopackages flatpak-repo

deltask do_fetch
deltask do_unpack
deltask do_patch
deltask do_configure
deltask do_compile
deltask do_install
deltask do_populate_lic
deltask do_populate_sysroot

FLATPAK_PUBLISH_REFS_DIR = "${FLATPAK_DEPLOY_DIR}/refs"
FLATPAK_PUBLISH_REPO ??= "${FLATPAK_DEPLOY_DIR}/repo"

# Refs to leave out, as regular expressions matched against the whole ref.
FLATPAK_PUBLISH_EXCLUDE ??= ""

# Package archs (directories under refs/) to publish; empty publishes all.
# Two builds of one ref for different CPU tunes or machines give different
# commits, and a repository holds one per ref: name the build to publish. A
# generic multiconfig deploys under its own name (vfpk-aarch64-generic).
FLATPAK_PUBLISH_PACKAGE_ARCHS ??= ""

# Recipes to build first; their refs are published either way once deployed.
FLATPAK_PUBLISH_RECIPES ??= ""

# Static deltas to generate for each ref that changed:
#   previous  from the commit published before, so an update is a few files
#             instead of every changed object
#   empty     from scratch, for installs over the network; about doubles
#             the repository's size
# Devices here get their first install at build time, so only previous by
# default. A delta lives as long as the commit it leads to.
FLATPAK_PUBLISH_DELTAS ??= "previous"

# The remote the repository is published as. With a URL, NAME.flatpakrepo is
# written into the repository, so syncing the directory publishes it too:
#   flatpak remote-add NAME URL/NAME.flatpakrepo
# It carries the public key of FLATPAK_GPGID, which a URL therefore needs.
FLATPAK_PUBLISH_REMOTE_NAME ??= ""
FLATPAK_PUBLISH_REMOTE_URL ??= ""
FLATPAK_PUBLISH_REMOTE_TITLE ??= ""
FLATPAK_PUBLISH_REMOTE_HOMEPAGE ??= ""

python () {
    import re
    for word in (d.getVar('FLATPAK_PUBLISH_DELTAS') or '').split():
        if word not in ('previous', 'empty'):
            bb.fatal("FLATPAK_PUBLISH_DELTAS: unknown '%s'; use previous and/or empty" % word)
    # Skipped rather than fatal: a URL set for every recipe would otherwise
    # stop every build, not just this one.
    if d.getVar('FLATPAK_PUBLISH_REMOTE_URL'):
        if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]*', d.getVar('FLATPAK_PUBLISH_REMOTE_NAME') or ''):
            raise bb.parse.SkipRecipe("FLATPAK_PUBLISH_REMOTE_URL is set; FLATPAK_PUBLISH_REMOTE_NAME "
                                      "must be a remote name")
        if not d.getVar('FLATPAK_GPGID'):
            raise bb.parse.SkipRecipe("FLATPAK_PUBLISH_REMOTE_URL is set, but FLATPAK_GPGID is not: the "
                                      ".flatpakrepo carries the key that signs the repository")
        # Each value is one line of a keyfile, where a backslash escapes.
        for var in ('FLATPAK_PUBLISH_REMOTE_URL', 'FLATPAK_PUBLISH_REMOTE_TITLE', 'FLATPAK_PUBLISH_REMOTE_HOMEPAGE'):
            if re.search(r'[\r\n\\]', d.getVar(var) or ''):
                raise bb.parse.SkipRecipe("%s contains a line break or a backslash" % var)
    for pn in (d.getVar('FLATPAK_PUBLISH_RECIPES') or '').split():
        d.appendVarFlag('do_flatpak_repo_index', 'depends', ' %s:do_deploy_flatpak' % pn)
}

def flatpak_publish_flatpakrepo(d, repo):
    """Write NAME.flatpakrepo, what 'flatpak remote-add' takes, into the
    repository when it has a URL, and remove any other."""
    import base64
    import glob

    # A remote renamed or no longer published leaves no file behind to sync.
    for old in glob.glob(os.path.join(repo, '*.flatpakrepo')):
        os.unlink(old)
    url = d.getVar('FLATPAK_PUBLISH_REMOTE_URL')
    if not url:
        return
    if not url.startswith('https://'):
        bb.warn("FLATPAK_PUBLISH_REMOTE_URL does not use https: %s" % url)

    lines = ['[Flatpak Repo]']
    if d.getVar('FLATPAK_PUBLISH_REMOTE_TITLE'):
        lines.append('Title=%s' % d.getVar('FLATPAK_PUBLISH_REMOTE_TITLE'))
    lines.append('Url=%s' % d.getVar('FLATPAK_PUBLISH_REMOTE_URL'))
    if d.getVar('FLATPAK_PUBLISH_REMOTE_HOMEPAGE'):
        lines.append('Homepage=%s' % d.getVar('FLATPAK_PUBLISH_REMOTE_HOMEPAGE'))
    # Binary, not armored: flatpak base64-decodes GPGKey into a keyring.
    lines.append('GPGKey=%s' % base64.b64encode(flatpak_repo_export_key(d)).decode('ascii'))

    path = os.path.join(repo, d.getVar('FLATPAK_PUBLISH_REMOTE_NAME') + '.flatpakrepo')
    # Written aside and renamed, so a sync never sees half of it.
    with open(path + '.tmp', 'w') as f:
        f.write('\n'.join(lines) + '\n')
    os.chmod(path + '.tmp', 0o644)
    os.replace(path + '.tmp', path)
    bb.note("wrote %s" % path)

python do_flatpak_repo_index () {
    import re
    refs_dir = d.getVar('FLATPAK_PUBLISH_REFS_DIR')
    repo = d.getVar('FLATPAK_PUBLISH_REPO')
    archs = (d.getVar('FLATPAK_PUBLISH_PACKAGE_ARCHS') or '').split()

    sources = []
    for arch in sorted(os.listdir(refs_dir)) if os.path.isdir(refs_dir) else []:
        if archs and arch not in archs:
            continue
        for pn in sorted(os.listdir(os.path.join(refs_dir, arch))):
            src = os.path.join(refs_dir, arch, pn, 'repo')
            if os.path.isfile(os.path.join(src, 'config')):
                sources.append(('%s/%s' % (arch, pn), src))
    if not sources:
        bb.fatal("no flatpak refs deployed under %s%s; build the producers first"
                 % (refs_dir, ' for %s' % ' '.join(archs) if archs else ''))

    excluded = [re.compile(p) for p in (d.getVar('FLATPAK_PUBLISH_EXCLUDE') or '').split()]
    def source_refs(src):
        return [ref for ref in flatpak_repo_ostree(d, ['--repo=%s' % src, 'refs']).split()
                if not any(x.fullmatch(ref) for x in excluded)]

    # One commit per ref: a ref built twice differently is a choice to make.
    owner = {}
    for name, src in sources:
        for ref in source_refs(src):
            commit = flatpak_repo_ostree(d, ['--repo=%s' % src, 'rev-parse', ref]).strip()
            if ref in owner and owner[ref][0] != commit:
                bb.fatal("%s is deployed by %s and %s at different commits; set "
                         "FLATPAK_PUBLISH_PACKAGE_ARCHS to the package archs to publish"
                         % (ref, owner[ref][1], name))
            owner[ref] = (commit, name)
    if not owner:
        bb.fatal("every deployed ref is excluded by FLATPAK_PUBLISH_EXCLUDE")

    flatpak_repo_check_signing(d)
    lock = bb.utils.lockfile(repo + '.lock')
    try:
        if not os.path.isfile(os.path.join(repo, 'config')):
            bb.utils.mkdirhier(repo)
            flatpak_repo_ostree(d, ['--repo=%s' % repo, 'init', '--mode=archive'])
        flatpak_repo_ostree(d, ['--repo=%s' % repo, 'config', 'set', 'core.min-free-space-size',
                                d.getVar('FLATPAK_REPO_MIN_FREE')])
        # What devices have now, while its objects are still here.
        published = {}
        for ref in flatpak_repo_ostree(d, ['--repo=%s' % repo, 'refs']).split():
            published[ref] = flatpak_repo_ostree(d, ['--repo=%s' % repo, 'rev-parse', ref]).strip()
        for name, src in sources:
            refs = source_refs(src)
            # pull-local with no refs would copy all of them.
            if refs:
                flatpak_repo_ostree(d, ['--repo=%s' % repo, 'pull-local', src] + refs)
        kinds = (d.getVar('FLATPAK_PUBLISH_DELTAS') or '').split()
        existing = set(flatpak_repo_ostree(d, ['--repo=%s' % repo, 'static-delta', 'list']).split())
        for ref, (commit, name) in sorted(owner.items()):
            old = published.get(ref)
            if 'previous' in kinds and old and old != commit and '%s-%s' % (old, commit) not in existing:
                flatpak_repo_ostree(d, ['--repo=%s' % repo, 'static-delta', 'generate',
                                        '--from=%s' % old, '--to=%s' % commit])
                bb.note("delta %s: %s -> %s" % (ref, old, commit))
            if 'empty' in kinds and commit not in existing:
                flatpak_repo_ostree(d, ['--repo=%s' % repo, 'static-delta', 'generate',
                                        '--empty', '--to=%s' % commit])
                bb.note("delta %s: from scratch -> %s" % (ref, commit))

        # Devices fetch the current commit of each ref; older ones are no
        # longer referenced. Pruning them also drops the deltas that led to
        # them.
        flatpak_repo_ostree(d, ['--repo=%s' % repo, 'prune', '--refs-only'])
        bb.utils.remove(os.path.join(repo, 'summary.sig'))
        args = ['--repo=%s' % repo, 'summary', '--update']
        if d.getVar('FLATPAK_GPGID'):
            args += ['--gpg-sign=%s' % d.getVar('FLATPAK_GPGID'), '--gpg-homedir=%s' % d.getVar('FLATPAK_GPGHOME')]
        else:
            bb.warn("%s has an unsigned summary: set FLATPAK_GPGID to sign it, or devices that "
                    "verify the remote's summary refuse it" % repo)
        flatpak_repo_ostree(d, args)
        flatpak_repo_ostree(d, ['--repo=%s' % repo, 'fsck', '--quiet'])
        flatpak_publish_flatpakrepo(d, repo)
    finally:
        bb.utils.unlockfile(lock)

    for ref, (commit, name) in sorted(owner.items()):
        bb.note("%s %s (%s)" % (ref, commit, name))
}
do_flatpak_repo_index[nostamp] = True
do_flatpak_repo_index[vardepsexclude] += "FLATPAK_GPGHOME"
addtask do_flatpak_repo_index after do_prepare_recipe_sysroot before do_build

EXCLUDE_FROM_WORLD = "True"
