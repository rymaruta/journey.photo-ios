#!/usr/bin/env python3
"""Web 版との突き合わせ（check-api-parity.py）がサーバーの口を読む形の回帰テスト。macOS/Xcode不要。

2026-11-12 確かめ役: user API の HTTP API に経路を足す別のスタック（serverless.<名前>.yml）を読むとき、
(1) user API の HttpApiId を取り込む設定だけを読む、(2) 正規表現はファイルごと・関数の並びの中だけにかける。
"""
import contextlib
import importlib.util
import io
import pathlib
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location("parity", pathlib.Path(__file__).with_name("check-api-parity.py"))
parity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parity)

USER = """service: photo-gallery-user-api
functions:
  getMyProfile:
    handler: src/a.b
    events:
      - httpApi:
          path: /user/profile
          method: GET
          authorizer:
            name: cognitoAuthorizer
"""

# user API の HTTP API に足す別スタック。最後の口はログイン不要で、その下の resources に authorizer の字がある
QR = """service: photo-gallery-profile-qr
provider:
  httpApi:
    id:
      Fn::ImportValue: sls-photo-gallery-user-api-${sls:stage}-HttpApiId
functions:
  getMyQr:
    handler: src/q.a
    events:
      - httpApi:
          path: /user/qr
          method: GET
          authorizer:
            type: jwt
            id:
              Ref: QrCognitoAuthorizer
  resolveQr:
    handler: src/q.c
    events:
      - httpApi:
          path: /qr/{token}
          method: GET
resources:
  Resources:
    QrCognitoAuthorizer:
      Type: AWS::ApiGatewayV2::Authorizer
      # authorizer の字（小文字）が口の続きに見えてはいけない
"""

# 別の API（user API ではない）に経路を足す設定。口として読まない
OTHER = """service: photo-gallery-other
provider:
  httpApi:
    id: abc123
functions:
  ping:
    handler: src/o.p
    events:
      - httpApi:
          path: /ping
          method: GET
"""


class ServerEndpointsTest(unittest.TestCase):
    def endpoints(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            (root / "api-user").mkdir()
            (root / "api-user" / "serverless.yml").write_text(USER, encoding="utf-8")
            (root / "api-user" / "serverless.profile-qr.yml").write_text(QR, encoding="utf-8")
            (root / "api-user" / "serverless.other.yml").write_text(OTHER, encoding="utf-8")
            return parity.server_endpoints(root)

    def test_reads_user_api_and_stacks_that_import_its_http_api(self):
        eps = self.endpoints()
        self.assertTrue(eps[("GET", "/user/profile")])
        self.assertTrue(eps[("GET", "/user/qr")])

    def test_public_route_at_the_end_is_not_read_as_authed(self):
        self.assertFalse(self.endpoints()[("GET", "/qr/{}")])

    def test_ignores_stacks_for_other_apis(self):
        self.assertNotIn(("GET", "/ping"), self.endpoints())


# 管理 API（user API とは別の HTTP API）。/admin/ 以下だけ読む。/photos/{id} は混ぜない
ADMIN = """service: photo-gallery-api
functions:
  getPhotosForAdmin:
    handler: src/photos.getPhotosForAdmin
    events:
      - httpApi:
          path: /admin/photos
          method: GET
          authorizer:
            name: cognitoAuthorizer
  updatePhoto:
    handler: src/photosMutate.updatePhoto
    events:
      - httpApi:
          path: /photos/{id}
          method: PUT
          authorizer:
            name: cognitoAuthorizer
"""


class AdminEndpointsTest(unittest.TestCase):
    def root(self, d, with_admin=True):
        root = pathlib.Path(d)
        (root / "api-user").mkdir()
        (root / "api-user" / "serverless.yml").write_text(USER, encoding="utf-8")
        if with_admin:
            (root / "api").mkdir()
            (root / "api" / "serverless.yml").write_text(ADMIN, encoding="utf-8")
        return root

    def test_reads_only_admin_routes_with_auth(self):
        with tempfile.TemporaryDirectory() as d:
            eps = parity.admin_endpoints(self.root(d))
        self.assertTrue(eps[("GET", "/admin/photos")], "認証つきで拾える")
        self.assertNotIn(("PUT", "/photos/{}"), eps, "user API と同じ綴りの道は混ぜない")

    def test_missing_file_means_not_seen_not_an_error(self):
        with tempfile.TemporaryDirectory() as d:
            root = self.root(d, with_admin=False)
            self.assertIsNone(parity.admin_endpoints(root))
            self.assertIn(("GET", "/user/profile"), parity.server_endpoints(root), "user API は今までどおり読む")

    def test_user_api_reading_is_unchanged_by_the_admin_file(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertNotIn(("GET", "/admin/photos"), parity.server_endpoints(self.root(d)))


class CountryTable(unittest.TestCase):
    """国の表（国旗の符号・代表の写真）の突き合わせ（2026-12-23）"""

    def problems(self, d, keys=None, covers=None):
        root = Path(d)
        (root / "lib/data").mkdir(parents=True, exist_ok=True)
        app = re.findall(r'"([^"]+)": Entry\(code: "([^"]+)", cover: "([^"]+)"\)',
                         (parity.HERE / "Sources/JourneyPhoto/Core/Text/CountryTable.swift").read_text(encoding="utf-8"))
        keys = {n: c for n, c, _ in app} | (keys or {})
        covers = {c: s for _, c, s in app} | (covers or {})
        (root / "lib/data/spotFeedShards.ts").write_text(
            "export const COUNTRY_SHARD_KEYS: X = {\n" + "".join(f'    {n}: "{c}",\n' for n, c in keys.items()) + "\n};\n",
            encoding="utf-8")
        (root / "lib/data/countryCovers.ts").write_text(
            "export const COUNTRY_COVERS: X = {\n" + "".join(f'    {c}: "{s}",\n' for c, s in covers.items()) + "\n};\n",
            encoding="utf-8")
        return parity.country_problems(root)

    def test_same_table_has_no_problem(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(self.problems(d), [])

    def test_new_country_wrong_code_and_other_cover_are_reported(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertIn("エクアドル", self.problems(d, keys={"エクアドル": "ec"})[0])
            self.assertIn("イギリス", self.problems(d, keys={"イギリス": "uk"})[0])
            self.assertIn("フランス", self.problems(d, covers={"fr": "louvre"})[0])

    def summary(self, d):
        """道具の全体を流して、最後の行を返す"""
        root = Path(d)
        (root / "api-user").mkdir(exist_ok=True)
        (root / "api-user/serverless.yml").write_text(USER, encoding="utf-8")
        out = io.StringIO()
        with mock.patch.object(sys, "argv", ["check-api-parity.py", d]), \
                mock.patch.object(parity, "notification_kind_problems", return_value=[]), contextlib.redirect_stdout(out):
            parity.main()
        return out.getvalue().strip().splitlines()[-1]

    def test_summary_says_when_the_table_was_not_seen(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(parity.country_problems(Path(d)), [], "見ていないだけなら NG にしない")
            self.assertEqual(self.summary(d), "国の表は見ていない（Web の lib/data が無い）")

    def test_summary_is_silent_when_the_table_was_seen(self):
        with tempfile.TemporaryDirectory() as d:
            self.problems(d)
            self.assertNotIn("国の表は見ていない", self.summary(d))


if __name__ == "__main__":
    unittest.main()
