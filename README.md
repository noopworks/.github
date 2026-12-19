# .github

Cấu hình và vận hành cấp org của Noopworks: mặc định cho các repo của org, và các job kiểm cấp org (vd kiểm ruleset của
repo public không bị đổi hay tắt).

Noopworks org-level configuration and operations: defaults for the org's repositories and org-wide audit jobs. Docs are in
Vietnamese.

## Kiểm ruleset (`ruleset-audit`)

Workflow `.github/workflows/ruleset-audit.yml` chạy hằng ngày trên runner của GitHub, cộng mỗi PR và mỗi lần chạy tay
(`workflow_dispatch`). Nó đọc API công khai, đối chiếu với [`audit/rulesets.json`](audit/rulesets.json) và đỏ khi:

- ruleset của `main` hoặc tag `v*` không còn, không `active`, mất rule (xoá, force push, PR, check bắt buộc; tag: xoá, cập nhật),
  hoặc check bắt buộc không ghim nguồn GitHub Actions;
- ruleset bị sửa sau lần duyệt (`updated_at` khác giá trị đã ghim). API công khai không trả danh sách bypass, nên đây là cách
  bắt việc thêm người bypass;
- org có repo public chưa khai trong cấu hình, cũng không nằm trong `exempt` kèm lý do.

Sửa ruleset có chủ đích ⇒ mở PR cập nhật `updated_at` (và `checks` nếu đổi); duyệt PR đó là chấp nhận thay đổi.

**Giới hạn:** đây là kiểm phát hiện, không ngăn trước. Ai có quyền admin vẫn tắt được ruleset lẫn workflow này; việc đó để lại
lần chạy đỏ hoặc dấu vết trong lịch sử repo. Ở repo public, GitHub tự tắt workflow theo lịch khi repo không có hoạt động 60
ngày.

Test bộ kiểm (fixture, không gọi mạng): `bash tests/run.sh`.

License: [Apache-2.0](LICENSE).
