# .github

Cấu hình và vận hành cấp org của Noopworks: mặc định cho các repo của org (ruleset cấp org, PR template), và các job kiểm
cấp org (vd kiểm ruleset của repo public không bị đổi hay tắt).

Noopworks org-level configuration and operations: defaults for the org's repositories and org-wide audit jobs. Docs are in
Vietnamese.

## Kiểm ruleset (`ruleset-audit`)

Workflow `.github/workflows/ruleset-audit.yml` (ruleset cấp repo của repo public, và ruleset cấp org ở mục dưới) chạy hằng ngày trên runner của GitHub, cộng mỗi PR và mỗi lần chạy tay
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

## Ruleset cấp org (`rulesets/org/`)

Ba ruleset áp cho mọi repo của org (`~ALL`, cả private lẫn public), không ai bypass. Owner tạo trên github.com: Settings →
Rules → Rulesets → New ruleset → **Import a ruleset**, chọn file. Sửa ruleset ⇒ sửa file ở đây qua PR trước, rồi import lại.

| File | Đích | Luật |
|---|---|---|
| [`default-branch.json`](rulesets/org/default-branch.json) | nhánh mặc định | cấm xoá, force push; lịch sử thẳng; chỉ qua PR (0 approval, chỉ squash, phải resolve conversation) |
| [`tags-v.json`](rulesets/org/tags-v.json) | tag `v*` | cấm xoá, sửa, force |
| [`push-secrets.json`](rulesets/org/push-secrets.json) | mọi push (GitHub chỉ áp cho repo private) | chặn `.env`, `*.local`, khoá/chứng chỉ (`*.pem`, `*.key`, `*.p12`, `*.pfx`, `id_*`), file > 10 MB |

- Check bắt buộc (`scan`, `test`, `audit`…) **không** đặt ở cấp org, vì repo chưa có workflow đó sẽ bị chặn mọi PR; mỗi repo
  giữ ruleset riêng cho check của nó. Các tầng chồng nhau thì GitHub áp luật chặt nhất.
- Repo rỗng: tạo commit đầu trên nhánh mặc định trước khi ruleset nhắm tới nó.
- Repo cần commit file bị chặn (vd chứng chỉ công khai làm fixture): thêm repo đó vào `exclude` của ruleset, ghi lý do ở PR.
- Chưa kiểm: cách GitHub khớp `**/` với file ở gốc repo, nên file liệt kê cả hai dạng (`.env` và `**/.env`).
- `ruleset-audit` theo dõi ruleset nhánh và tag (đọc qua repo `.github`; mỗi repo public trong cấu hình phải nằm trong phạm vi
  của chúng). **Không** theo dõi được push ruleset: GitHub chỉ áp và chỉ hiện nó ở repo private, mà `GITHUB_TOKEN` của repo
  này không đọc được repo khác. Phạm vi ở repo private cũng không kiểm được (cần GitHub App).
- File JSON giữ đúng giá trị GitHub trả sau khi import (kể cả mặc định GitHub tự thêm); điều kiện `repository_name` lấy từ file,
  vì endpoint của repo không trả nó.

License: [Apache-2.0](LICENSE).
