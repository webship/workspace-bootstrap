#!/usr/bin/env bash

# Bootstrap for the Webship Workspace: serve the components demo site of the Bootstrap step pack in
# a container, and wire the step pack into the testing setup of such a site.
#
# Placed by `plugins.sh --install bootstrap` in core/scripts/plugins/bootstrap/functions/, where
# bootstrap sources it after the core's own functions. Everything runs in the project's container
# (DDEV by default), never on the host: the demo site is a folder of static pages (site/, taken
# from the demo-site/ folder of the step pack's repository), served by the container's web server.
# There is no database.
#
# The runtimes: a demo site is built on DDEV, or with --runtime on Docker Compose, Podman or a
# Kubernetes cluster. The commands are the same on each: `ddev <verb>` is DDEV itself on a DDEV
# project, and on another runtime the core's layer (fun-runtime.sh) gives the verb its meaning
# there, with its php stack: Apache serves site/ (site/4.6 for 4.6), and there is no database. What
# differs is in four places, each behind bootstrap_runtime: the address (bootstrap_url), the mark of a
# project of this builder (a file on DDEV, the claim of the x-webship block elsewhere), the version
# served (in that file on DDEV, `bootstrap_version` of the x-webship block elsewhere), and how a
# project is known (bootstrap_is_project).
#
# The demo site is static: it has no accounts. The components are not a platform and the container
# tool has no project type for them, so a project of this builder is recognised by a file
# (.ddev/config.bootstrap.yaml, written by the builder), and four names are the ones the core's
# tools look for:
#   set_bootstrap_users          an empty list: there are no accounts  (cmd-tools-add-users.sh <project> bootstrap)
#   add_bootstrap_users          says so, and adds nothing             (the same tool)
#   cancel_bootstrap_users       says so, and removes nothing          (cmd-tools-cancel-users.sh <project> bootstrap)
#   testing_configure_bootstrap  the step pack in the testing stack    (cmd-tools-testing.sh <project>)
#
# Any other project whose theme uses the components gets the step pack from the core:
#   cmd-tools-testing.sh <project> --add-steps bootstrap

# The step pack a demo site is tested with, and the release line it is required at.
readonly BOOTSTRAP_STEPS_PACKAGE='@webship-js/bootstrap-steps';
readonly BOOTSTRAP_STEPS_VERSION='^2.0.0';

# Where the demo site lives in the web container.
readonly BOOTSTRAP_SITE='/var/www/html/site';

# The runtimes a demo site is built on. Lando and Docksal are runtimes of the workspace too, not
# proven for this builder yet: it says so and stops, rather than build there by accident.
readonly BOOTSTRAP_RUNTIMES='ddev docker podman kubernetes';

# A static site has no accounts: the list is empty.
function set_bootstrap_users() {
  users=();
}

# The runtime of the project in this folder, or of a new build (--runtime, else the workspace's
# setting, else DDEV). A core without the runtime layer has DDEV only.
function bootstrap_runtime() {
  if declare -f runtime_of > /dev/null ; then runtime_of ; else echo 'ddev' ; fi
}

# The address of the site in this folder: https://<name>.ddev.site on DDEV, http://127.0.0.1:<port>
# on Docker Compose and Podman, the node's address and a port on Kubernetes. Asked after `ddev config`.
function bootstrap_url() {
  if declare -f rt_url > /dev/null ; then rt_url ; else echo "https://${PROJECT_NAME}.ddev.site" ; fi
}

# Is this folder a project of the Bootstrap builder? On DDEV the builder leaves
# .ddev/config.bootstrap.yaml in it; on another runtime it claims the project (`platform: bootstrap`
# in the x-webship block).
function bootstrap_is_project() {
  local project_path="$1";
  if declare -f rt_is_platform > /dev/null ; then rt_is_platform "${project_path}" bootstrap ; return $? ; fi
  [ -f "${project_path}/.ddev/config.bootstrap.yaml" ] ;
}

# The version of the components a demo site serves (5.3 or 4.6), as the builder wrote it: in
# .ddev/config.bootstrap.yaml on DDEV, `bootstrap_version` of the x-webship block elsewhere.
function bootstrap_served_version() {
  local project_path="$1" v="" ;
  v="$(sed -n 's/^# version: //p' "${project_path}/.ddev/config.bootstrap.yaml" 2>/dev/null | head -n 1)" ;
  if [ -z "${v}" ] && declare -f rt_meta > /dev/null ; then v="$(rt_meta bootstrap_version "${project_path}")" ; fi
  echo "${v}" ;
}

# What the container tool is told about the site: the web server serves the pages of the version
# asked for (site/ for 5.3, site/4.6 for 4.6) as they are. The file also marks the project as one
# of this builder.
function bootstrap_write_ddev_config() {
  local project_path="$1" version="$2" source="$3" ref="$4";
  mkdir -p "${project_path}/.ddev" || return 1 ;
  cat > "${project_path}/.ddev/config.bootstrap.yaml" <<YAMLEOF
# The components demo site of the Bootstrap step pack. Written by the Bootstrap builder of the
# workspace; build again rather than editing by hand.
# version: ${version}
# source: ${source}${ref:+ (${ref})}
# The web server serves the static pages of site/ (site/4.6 for version 4.6): there is no database.
YAMLEOF
}

# Wait until the web server answers with the demo site's home page.
function bootstrap_wait() {
  local attempt ;
  for attempt in $(seq 1 30) ; do
    if ddev exec "curl -fsS -o /dev/null http://127.0.0.1/index.html" > /dev/null 2>&1 ; then
      return 0 ;
    fi
    sleep 2 ;
  done
  echo "The web server of the project does not answer with the demo site." ;
  return 1 ;
}

# Build a demo site from nothing: the container, the pages of the step pack, and with --install the
# site started and checked.
function bootstrap_build() {
  trim_project_name ;
  local base_url runtime ;
  runtime="$(bootstrap_runtime)" ;
  if [ "${RUNTIME:-_none_}" != '_none_' ] && [ "${RUNTIME}" != "${runtime}" ] ; then
    echo "--runtime ${RUNTIME} needs a Webship Workspace with the container runtimes (webship/workspace#694): update the workspace, or build on DDEV." ;
    exit 1 ;
  fi
  case " ${BOOTSTRAP_RUNTIMES} " in
    *" ${runtime} "*) ;;
    *) echo "The demo site builds on ddev, docker, podman or kubernetes, not on ${runtime} yet: build with --runtime ddev (or docker, podman, kubernetes)." ; exit 1 ;;
  esac
  local version="${BOOTSTRAP:-${site_bootstrap_version:-5.3}}" ;
  local source="${SOURCE:-${site_source}}" ;
  local ref="${REF:-${site_source_ref:-}}" ;
  local project_path="${WORKSPACE_ROOT}/${doc_name}/${PROJECT_NAME}" ;
  local docroot="site" ;
  [ "${version}" == "4.6" ] && docroot="site/4.6" ;

  cd ${WORKSPACE_ROOT}/${doc_name} || exit 1 ;

  drop_database ;
  rm -rf "${PROJECT_NAME:?}" ;
  mkdir -p "${PROJECT_NAME}/site" ;
  cd "${project_path}" || exit 1 ;

  # A web server and no database: the site is static pages, served as they are.
  ddev config --project-type=php --docroot="${docroot}" --project-name=${PROJECT_NAME} \
    --omit-containers=db --nodejs-version=$(ddev_nodejs_version) || exit 1 ;
  # The mark of a project of this builder, with the version it serves: DDEV's own file on DDEV, the
  # claim and a key of the x-webship block on another runtime (what rt_is_platform and rt_meta read).
  if [ "${runtime}" = 'ddev' ] ; then
    bootstrap_write_ddev_config "${project_path}" "${version}" "${source}" "${ref}" || exit 1 ;
  else
    { declare -f rt_claim > /dev/null && rt_claim bootstrap && { ! declare -f rt_meta_set > /dev/null || rt_meta_set bootstrap_version "${version}" "${project_path}" ; } ; } \
      || { echo "The project could not be marked as a demo site of the Bootstrap builder (rt_claim, webship/workspace#694)." ; exit 1 ; } ;
  fi
  # The address is the runtime's to say, once the project is configured: never a written ddev.site.
  base_url="$(bootstrap_url)" ;
  ddev_up start -y || exit 1 ;

  echo "Getting the demo site: ${source}${ref:+ at ${ref}}" ;
  ddev exec "rm -rf /tmp/components-demo && git clone --quiet --depth 1 ${ref:+--branch '${ref}'} '${source}' /tmp/components-demo" \
    || { echo "The demo site could not be cloned from ${source}${ref:+ at ${ref}}." ; exit 1 ; } ;
  ddev exec "test -f /tmp/components-demo/demo-site/index.html && cp -a /tmp/components-demo/demo-site/. ${BOOTSTRAP_SITE}/ && rm -rf /tmp/components-demo" \
    || { echo "${source} has no demo-site/ folder with an index.html." ; exit 1 ; } ;
  if [ ! -f "${project_path}/${docroot}/index.html" ] ; then
    echo "The demo site has no pages for version ${version} (${docroot}/index.html)." ;
    exit 1 ;
  fi
  # The demo site's own DDEV project (demo-site/.ddev, for a person who starts it by hand) is not this
  # project's: it goes, so that nothing in site/ names another project.
  rm -rf "${project_path:?}/site/.ddev" ;

  [ "${ADD_USERS}" == 'yes' ] && echo "--add-users: the demo site is static and has no accounts; nothing is added." ;

  if [ "${INSTALL}" == 'yes' ] ; then
    bootstrap_wait || exit 1 ;
    echo "${doc_name} ${PROJECT_NAME} is served: the components of version ${version}, $(find "${project_path}/${docroot}" -maxdepth 1 -name '*.html' | wc -l) pages.";
    echo "Go to ${base_url}";
  else
    ddev stop ;
    echo "${doc_name} ${PROJECT_NAME} is ready: the components of version ${version}.";
    if [ "${runtime}" = 'ddev' ] ; then
      echo "Serve it with: cd ${PROJECT_NAME} && ddev start   (or build with --install)";
    else
      echo "Serve it with Start in its row of the dashboard (or build with --install)";
    fi
  fi

  if [ "${LAUNCH}" == 'yes' ] ; then
    ddev launch ;
  fi

  cd ${WORKSPACE_ROOT}/${doc_name};
}

# A static site has no accounts: there is nothing to add, and nothing to remove.
function add_bootstrap_users() {
  echo "The components demo site is static: it has no accounts, so there are none to add." ;
}

function cancel_bootstrap_users() {
  echo "The components demo site is static: it has no accounts, so there are none to remove." ;
}

# The step pack in the testing stack of a demo site. The core's testing_configure calls this in the
# project folder once webship-js is scaffolded and before the dependencies are installed; for a
# project that is not a demo site of this builder it changes nothing (any other project gets the
# pack with the core's --add-steps).
#
# It adds the pack to package.json, lists its step definitions in cucumber.js after webship-js's
# own, sets the tags of the version served (the 4.6 pages leave out what only version 5 has), and
# writes a first feature when the project has none of its own. There is no users registry: the
# site has no accounts. Every part is skipped when it is already there, so a second run adds what
# the first missed and never resets a suite. The suite is the project's (its package.json,
# cucumber.js and tests/ are next to site/, not in it).
function testing_configure_bootstrap() {
  local project_path="$1";
  bootstrap_is_project "${project_path}" || return 0 ;
  if [ ! -f "${project_path}/cucumber.js" ] || [ ! -f "${project_path}/package.json" ] ; then
    echo "  Bootstrap: cucumber.js is not here yet — run the testing setup again once webship-js is scaffolded." ;
    return 1 ;
  fi

  local version ;
  version="$(bootstrap_served_version "${project_path}")" ;
  echo "Adding the Bootstrap step pack (${BOOTSTRAP_STEPS_PACKAGE} ${BOOTSTRAP_STEPS_VERSION}) for the pages of version ${version:-5.3}.";

  python3 - "${project_path}" "${BOOTSTRAP_STEPS_PACKAGE}" "${BOOTSTRAP_STEPS_VERSION}" "${version:-5.3}" <<'PYEOF' || return 1
import json, re, sys

project, pack, version, served = sys.argv[1:5]

# package.json: the pack as a dev dependency, at the release line this plugin was proven on.
pkg_file = project + '/package.json'
pkg = json.load(open(pkg_file))
if pack not in pkg.get('dependencies', {}) and pack not in pkg.get('devDependencies', {}):
    pkg.setdefault('devDependencies', {})[pack] = version
    open(pkg_file, 'w').write(json.dumps(pkg, indent=2) + '\n')
    print('  package.json: %s %s' % (pack, version))

# cucumber.js: the pack's step definitions after webship-js's own.
cucumber_file = project + '/cucumber.js'
src = open(cucumber_file).read()
before = src

if ('node_modules/%s/' % pack) not in src:
    line = "'node_modules/%s/tests/step-definitions/*.js'," % pack
    core = re.search(r"^([ \t]*)'node_modules/webship-js/tests/step-definitions/[^']*',.*$", src, re.M)
    opening = re.search(r"^([ \t]*)require:[ \t]*\[[ \t]*$", src, re.M)
    if core:
        src = src[:core.end()] + '\n' + core.group(1) + line + src[core.end():]
    elif opening:
        src = src[:opening.end()] + '\n' + opening.group(1) + '  ' + line + src[opening.end():]
    else:
        sys.exit("  cucumber.js has no require list this can add to. Add this line to it:\n    " + line)
    print('  cucumber.js: the step definitions of %s' % pack)

# The tags of the version served: the scenarios the pack tags for one version stay out of a run
# against the other (@v5: what only version 5 has; @v4: the 4.6 pages only).
skip = '@v5' if served == '4.6' else '@v4'
if 'tags:' not in src:
    opening = re.search(r"^([ \t]*)paths:.*$", src, re.M)
    if opening:
        src = src[:opening.end()] + '\n' + opening.group(1) + "tags: process.env.CUCUMBER_TAGS || 'not @wip and not %s'," % skip + src[opening.end():]
        print('  cucumber.js: the tags of the pages of version %s (not %s)' % (served, skip))

if src != before:
    open(cucumber_file, 'w').write(src)
PYEOF

  # A first feature, when the project has none for the site yet: the components script, a dialog, a
  # panel, a menu and the navigation bar on a narrow screen, on the pages of either version.
  local feature="${WORKSPACE_SCRIPTS}/plugins/bootstrap/site.feature" ;
  if [ -f "${feature}" ] && [ ! -f "${project_path}/tests/features/site.feature" ] ; then
    mkdir -p "${project_path}/tests/features" && cp "${feature}" "${project_path}/tests/features/site.feature" \
      && echo "  tests/features/site.feature: a first feature for the site" ;
  fi
}
