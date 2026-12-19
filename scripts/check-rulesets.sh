#!/usr/bin/env bash
# check-rulesets.sh — kiểm ruleset của các repo public trong org (cấp repo và cấp org) không bị mất, tắt hay sửa sau lần duyệt.
#
#   scripts/check-rulesets.sh [audit/rulesets.json]
#
# Chỉ đọc API công khai (repo public đọc được ruleset không cần quyền admin). GITHUB_TOKEN nếu có chỉ để tăng hạn mức gọi.
# API công khai không trả bypass_actors, nên mọi sửa ruleset (kể cả thêm người bypass) được bắt qua `updated_at` đã ghim:
# sửa ruleset có chủ đích ⇒ mở PR cập nhật `updated_at` trong audit/rulesets.json, người duyệt PR là người chấp nhận thay đổi.
# Thử nghiệm: RS_FIXTURES=<thư mục> đọc JSON từ file thay vì gọi API (tên file = đường dẫn API, '/' đổi thành '_').
# Mã thoát: 0 khớp | 1 lệch | 2 lỗi dùng/gọi API.
set -u

CONF=${1:-audit/rulesets.json}
API=${GITHUB_API_URL:-https://api.github.com}
command -v jq >/dev/null 2>&1 || { echo "cần jq" >&2; exit 2; }
[ -r "$CONF" ] || { echo "không đọc được $CONF" >&2; exit 2; }

# utc <thời điểm ISO 8601> → dạng UTC chuẩn để so (API trả múi giờ khác nhau tuỳ token). Cần GNU date (runner ubuntu).
utc() { date -u -d "$1" +%Y-%m-%dT%H:%M:%S.%3NZ 2>/dev/null || printf '%s' "$1"; }

fail=0
nbad=0
bad() { printf '✗ %s\n' "$*"; fail=1; nbad=$((nbad + 1)); }
good() { printf '✓ %s\n' "$*"; }

# get <đường dẫn API> → in JSON; trả 4 nếu 404, 2 nếu lỗi khác
get() {
  if [ -n "${RS_FIXTURES:-}" ]; then
    local f
    f="$RS_FIXTURES/$(printf '%s' "$1" | sed 's#^/##; s#[/?=&]#_#g').json"
    [ -f "$f" ] || return 4
    cat "$f"; return 0
  fi
  local out code
  out=$(curl -sS -w '\n%{http_code}' -H 'Accept: application/vnd.github+json' \
        ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "$API$1") || return 2
  code=${out##*$'\n'}; out=${out%$'\n'*}
  case $code in 200) printf '%s' "$out" ;; 404) return 4 ;; *) echo "API $1 → HTTP $code" >&2; return 2 ;; esac
}

org=$(jq -r .org "$CONF")
app=$(jq -r .github_actions_app_id "$CONF")

check_ruleset() {   # <repo> <main|tags>
  local repo=$1 kind=$2 id want_upd js rc
  id=$(jq -r ".repos[\"$repo\"].$kind.id // empty" "$CONF")
  want_upd=$(jq -r ".repos[\"$repo\"].$kind.updated_at // empty" "$CONF")
  [ -n "$id" ] || { bad "$repo: cấu hình thiếu ruleset $kind"; return; }
  js=$(get "/repos/$org/$repo/rulesets/$id"); rc=$?
  case $rc in 0) ;; 4) bad "$repo/$kind: ruleset $id không còn"; return ;; *) echo "lỗi gọi API" >&2; exit 2 ;; esac
  local where="$repo/$kind (ruleset $id)" before=$nbad
  [ "$(printf '%s' "$js" | jq -r .enforcement)" = active ] || bad "$where: enforcement = $(printf '%s' "$js" | jq -r .enforcement), không phải active"
  [ "$(utc "$(printf '%s' "$js" | jq -r .updated_at)")" = "$(utc "$want_upd")" ] \
    || bad "$where: đã sửa lúc $(printf '%s' "$js" | jq -r .updated_at) sau lần duyệt ($want_upd) — rule, điều kiện hoặc bypass có thể đã đổi"
  local types; types=$(printf '%s' "$js" | jq -r '[.rules[].type] | join(" ")')
  local need inc
  if [ "$kind" = main ]; then
    need="deletion non_fast_forward pull_request required_status_checks"; inc="~DEFAULT_BRANCH"
  else
    need="deletion update"; inc="refs/tags/v*"
  fi
  printf '%s' "$js" | jq -e --arg i "$inc" '.conditions.ref_name.include | index($i)' >/dev/null \
    || bad "$where: điều kiện không còn gồm $inc"
  local t
  for t in $need; do
    case " $types " in *" $t "*) ;; *) bad "$where: thiếu rule $t" ;; esac
  done
  if [ "$kind" = main ]; then
    local c
    while IFS= read -r c; do
      [ -n "$c" ] || continue
      printf '%s' "$js" | jq -e --arg c "$c" --argjson a "$app" \
        '[.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[]
          | select(.context == $c and .integration_id == $a)] | length > 0' >/dev/null \
        || bad "$where: check bắt buộc '$c' không còn hoặc không ghim nguồn GitHub Actions ($app)"
    done <<<"$(jq -r ".repos[\"$repo\"].main.checks[]" "$CONF")"
  fi
  [ "$nbad" -ne "$before" ] || good "$where"
}

# Ruleset cấp org (nhánh mặc định, tag v*): đọc qua một repo public (endpoint repo không trả điều kiện repository_name,
# nên phạm vi được kiểm bằng việc từng repo public trong cấu hình đều thấy ruleset đó, ở vòng lặp dưới).
check_org_ruleset() {   # <branch|tags>
  local kind=$1 id want_upd via js rc
  id=$(jq -r ".org_rulesets.$kind.id // empty" "$CONF")
  want_upd=$(jq -r ".org_rulesets.$kind.updated_at // empty" "$CONF")
  via=$(jq -r '.org_rulesets.read_via // empty' "$CONF")
  if [ -z "$id" ] || [ -z "$via" ]; then bad "org: cấu hình thiếu ruleset cấp org $kind"; return; fi
  js=$(get "/repos/$org/$via/rulesets/$id"); rc=$?
  case $rc in 0) ;; 4) bad "org/$kind: ruleset $id không còn"; return ;; *) echo "lỗi gọi API" >&2; exit 2 ;; esac
  local where="org/$kind (ruleset $id)" before=$nbad
  [ "$(printf '%s' "$js" | jq -r .source_type)" = Organization ] || bad "$where: không còn là ruleset cấp org"
  [ "$(printf '%s' "$js" | jq -r .enforcement)" = active ] || bad "$where: enforcement = $(printf '%s' "$js" | jq -r .enforcement), không phải active"
  [ "$(utc "$(printf '%s' "$js" | jq -r .updated_at)")" = "$(utc "$want_upd")" ] \
    || bad "$where: đã sửa lúc $(printf '%s' "$js" | jq -r .updated_at) sau lần duyệt ($want_upd) — rule, điều kiện hoặc bypass có thể đã đổi"
  local types need inc t
  types=$(printf '%s' "$js" | jq -r '[.rules[].type] | join(" ")')
  if [ "$kind" = branch ]; then
    need="deletion non_fast_forward required_linear_history pull_request"; inc="~DEFAULT_BRANCH"
  else
    need="deletion update non_fast_forward"; inc="refs/tags/v*"
  fi
  printf '%s' "$js" | jq -e --arg i "$inc" '.conditions.ref_name.include | index($i)' >/dev/null \
    || bad "$where: điều kiện không còn gồm $inc"
  for t in $need; do
    case " $types " in *" $t "*) ;; *) bad "$where: thiếu rule $t" ;; esac
  done
  if [ "$kind" = branch ]; then
    printf '%s' "$js" | jq -e '[.rules[] | select(.type == "pull_request") | .parameters.allowed_merge_methods] == [["squash"]]' >/dev/null \
      || bad "$where: PR không còn chỉ cho squash"
  fi
  [ "$nbad" -ne "$before" ] || good "$where"
}

check_org_ruleset branch
check_org_ruleset tags

for repo in $(jq -r '.repos | keys[]' "$CONF"); do
  check_ruleset "$repo" main
  check_ruleset "$repo" tags
  # repo phải nằm trong phạm vi của ruleset cấp org
  parents=$(get "/repos/$org/$repo/rulesets?includes_parents=true") || { echo "lỗi liệt kê ruleset của $repo" >&2; exit 2; }
  for kind in branch tags; do
    oid=$(jq -r ".org_rulesets.$kind.id // empty" "$CONF")
    [ -n "$oid" ] || continue
    if printf '%s' "$parents" | jq -e --argjson i "$oid" 'map(select(.id == $i)) | length > 0' >/dev/null; then
      good "$repo: trong phạm vi ruleset cấp org $kind ($oid)"
    else
      bad "$repo: không còn trong phạm vi ruleset cấp org $kind ($oid)"
    fi
  done
done

# Mọi repo public của org phải nằm trong cấu hình hoặc danh sách miễn trừ có lý do.
repos_js=$(get "/orgs/$org/repos?type=public&per_page=100") || { echo "lỗi liệt kê repo của org" >&2; exit 2; }
for r in $(printf '%s' "$repos_js" | jq -r '.[] | select(.archived | not) | .name'); do
  if jq -e --arg r "$r" '.repos[$r] != null' "$CONF" >/dev/null; then continue; fi
  why=$(jq -r --arg r "$r" '.exempt[$r] // empty' "$CONF")
  if [ -n "$why" ]; then printf '• %s: miễn trừ — %s\n' "$r" "$why"; else bad "$r: repo public chưa có trong audit/rulesets.json"; fi
done

[ "$fail" -eq 0 ] && echo "Khớp." || echo "Có lệch (xem ✗)."
exit "$fail"
