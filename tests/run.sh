#!/usr/bin/env bash
# tests/run.sh — kiểm scripts/check-rulesets.sh bằng fixture (không gọi mạng). Cần jq.
set -u
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/rs-test.XXXXXX"); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
F="$ROOT/tests/fixtures"

# case <mô tả> <mã thoát mong đợi> <chuỗi phải có trong output | -> [lệnh jq sửa fixture: <file> <biểu thức>]
case_() {
  local desc=$1 want=$2 grepfor=$3; shift 3
  rm -rf "$T/fx"; cp -R "$F" "$T/fx"
  if [ $# -gt 0 ]; then
    local f="$T/fx/$1.json"
    if [ "$2" = DELETE ]; then rm -f "$f"; else jq "$2" "$f" > "$f.new" && mv "$f.new" "$f"; fi
  fi
  local out rc
  out=$(cd "$ROOT" && RS_FIXTURES="$T/fx" GITHUB_TOKEN='' scripts/check-rulesets.sh "${CONF_T:-audit/rulesets.json}" 2>&1); rc=$?
  if [ "$rc" -eq "$want" ] && { [ "$grepfor" = - ] || printf '%s\n' "$out" | grep -qF -- "$grepfor"; }; then
    pass=$((pass + 1)); printf '  ✓ %s\n' "$desc"
  else
    fail=$((fail + 1)); printf '  ✗ %s (rc=%s)\n' "$desc" "$rc"; printf '%s\n' "$out" | sed 's/^/      /'
  fi
}

M=repos_noopworks_githooks_rulesets_29979488
G=repos_noopworks_githooks_rulesets_29979489
O=orgs_noopworks_repos_type_public_per_page_100
OB=repos_noopworks_.github_rulesets_29992448
OT=repos_noopworks_.github_rulesets_29992481
P=repos_noopworks_githooks_rulesets_includes_parents_true

case_ "khớp với fixture hiện tại" 0 "Khớp."
case_ "ruleset main bị tắt" 1 "không phải active" "$M" '.enforcement = "disabled"'
case_ "ruleset main bị sửa (updated_at đổi)" 1 "sau lần duyệt" "$M" '.updated_at = "2027-01-01T00:00:00.000Z"'
case_ "ruleset main bị xoá" 1 "không còn" "$M" DELETE
case_ "mất check bắt buộc" 1 "test (macos-latest)" "$M" \
  '(.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks) |= map(select(.context != "test (macos-latest)"))'
case_ "check không ghim GitHub Actions" 1 "không ghim nguồn" "$M" \
  '(.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[] | select(.context == "scan") | .integration_id) = null'
case_ "mất rule chặn force push" 1 "thiếu rule non_fast_forward" "$M" '.rules |= map(select(.type != "non_fast_forward"))'
case_ "điều kiện không còn nhánh mặc định" 1 "không còn gồm ~DEFAULT_BRANCH" "$M" '.conditions.ref_name.include = ["refs/heads/dev"]'
case_ "ruleset tag mất rule update" 1 "thiếu rule update" "$G" '.rules |= map(select(.type != "update"))'
case_ "repo public mới chưa khai" 1 "repo public chưa có" "$O" '. + [{"name": "new-repo", "archived": false}]'
case_ "repo public đã archive thì bỏ qua" 0 "Khớp." "$O" '. + [{"name": "old-repo", "archived": true}]'
jq '.exempt["new-repo"] = "thử miễn trừ"' "$ROOT/audit/rulesets.json" > "$T/conf-exempt.json"
CONF_T="$T/conf-exempt.json" case_ "repo miễn trừ có lý do" 0 "miễn trừ" "$O" '. + [{"name": "new-repo", "archived": false}]'
case_ "updated_at khác múi giờ nhưng cùng thời điểm vẫn khớp" 0 "Khớp." "$M" \
  '.updated_at = "2026-12-19T17:54:28.166+07:00"'

# Ruleset cấp org
case_ "ruleset cấp org nhánh bị tắt" 1 "org/branch (ruleset 29992448): enforcement" "$OB" '.enforcement = "evaluate"'
case_ "ruleset cấp org nhánh bị sửa" 1 "sau lần duyệt" "$OB" '.updated_at = "2027-01-01T00:00:00.000Z"'
case_ "ruleset cấp org nhánh bị xoá" 1 "org/branch: ruleset 29992448 không còn" "$OB" DELETE
case_ "ruleset cấp org nhánh mất rule PR" 1 "thiếu rule pull_request" "$OB" '.rules |= map(select(.type != "pull_request"))'
case_ "ruleset cấp org nhánh cho thêm merge commit" 1 "không còn chỉ cho squash" "$OB" \
  '(.rules[] | select(.type == "pull_request") | .parameters.allowed_merge_methods) = ["squash", "merge"]'
case_ "ruleset cấp org tag mất rule update" 1 "thiếu rule update" "$OT" '.rules |= map(select(.type != "update"))'
case_ "repo ra khỏi phạm vi ruleset cấp org" 1 "githooks: không còn trong phạm vi ruleset cấp org branch" "$P" \
  'map(select(.id != 29992448))'

printf '\n%d đạt, %d lỗi\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
