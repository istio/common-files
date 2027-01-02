#!/bin/bash

# Copyright Istio Authors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# shellcheck source-path=SCRIPTDIR
# Mocked Cilium provisioning tests, run by the repository's lint target.
set -euo pipefail

# shellcheck source=./kind_provisioner.sh
source "$(dirname "$0")/kind_provisioner.sh"
set +x

calls=$(mktemp)
trap 'rm -f "${calls}"' EXIT
function docker() {
  printf '%s\n' "$@" >> "${calls}"
  printf '%s\n' "${api_host}"
  return "${docker_status}"
}
function helm() {
  printf '%s\n' "$@" >> "${calls}"
  return "${helm_status}"
}
function kubectl() {
  printf '%s\n' "$@" >> "${calls}"
  return "${kubectl_status}"
}

function assert_status() {
  local expected="${1}"
  shift
  local actual=0
  "$@" || actual=$?
  if [[ "${actual}" != "${expected}" ]]; then
    echo "Expected exit status ${expected}, got ${actual}: $*" >&2
    exit 1
  fi
}

KIND_IP_FAMILY=ipv4
api_host=172.18.0.2
helm_status=0
docker_status=0
kubectl_status=0
install_cilium test-cluster
for flag in '1.18.17' 'bpf.hostLegacyRouting=false' 'bpf.masquerade=true' \
  'endpointRoutes.enabled=true' 'cni.exclusive=false' 'kubeProxyReplacement=true' \
  'k8sServiceHost=172.18.0.2' 'test-cluster-control-plane' 'daemonset/cilium'; do
  grep -Fxq -- "${flag}" "${calls}"
done

: > "${calls}"
CILIUM_VERSION=1.19.0 install_cilium test-cluster
grep -Fxq -- '1.19.0' "${calls}"

KIND_IP_FAMILY=dual
if install_cilium test-cluster; then
  echo "Expected unsupported IP family to fail." >&2
  exit 1
fi

KIND_IP_FAMILY=ipv4
api_host=""
if install_cilium test-cluster; then
  echo "Expected missing API address to fail." >&2
  exit 1
fi

api_host=172.18.0.2
docker_status=17
assert_status 17 install_cilium test-cluster

docker_status=0
helm_status=23
: > "${calls}"
assert_status 23 install_cilium test-cluster

if grep -Fxq 'daemonset/cilium' "${calls}"; then
  echo "Must not report rollout success after Helm fails." >&2
  exit 1
fi

helm_status=0
kubectl_status=29
assert_status 29 install_cilium test-cluster

# Exercise the caller too: its later setup steps must not mask install failures.
function kind() {
  return 0
}
function yq() {
  return 0
}
DEFAULT_CLUSTER_YAML=unused.yaml
KUBERNETES_CNI=cilium
kubectl_status=0
helm_status=23
assert_status 23 setup_kind_cluster test-cluster "" "" true false
helm_status=0
kubectl_status=29
assert_status 29 setup_kind_cluster test-cluster "" "" true false
