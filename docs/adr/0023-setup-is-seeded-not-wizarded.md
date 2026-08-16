# 23. セットアップは `hermes setup` ウィザードではなく、リポジトリの種で行う

Hermes には対話式のセットアップウィザード（`hermes setup`。quick setup / full setup /
blank slate）がある。**これを使わない。** `Makefile` にターゲットも置かない。

## 同じ2ファイルを作るだけ

公式ドキュメントによると、ウィザードの成果物は次の2つ。

| ウィザードが書く先 | このリポジトリでの正 |
|---|---|
| `~/.hermes/.env`（秘密） | `data/.env` ← `.env.example` を `scripts/seed.sh` がコピー |
| `~/.hermes/config.yaml`（設定） | `data/config.yaml` ← `config/config.yaml` を同上 |

**対話で作るか、リポジトリの種として宣言で持つかの違いしかない。** 種を持っている以上、
ウィザードには仕事がない。

先行例の `nerdhealth-agent` も、ドキュメント上の手順は `make seed` → `data/.env` を編集 →
`make up` で、ウィザードを通していない。稼働中の `data/.env` のキーが種のテンプレと完全に
一致していること、`data/config.yaml` に種の値（`provider: custom:sakana` / `context_length:
200000` / `key_env: OPENAI_API_KEY`）がそのまま生きていることで確認した。

## 種のほうが積極的に正しい理由

1. **CI が種を前提にしている。** `reseed` ジョブが `prompts/` と `config/` を稼働環境へ
   押し込む。ウィザードを正にすると、CI が上書きするたびに設定が食い違う。
2. **設定が git に乗り、レビューでき、CI が検証する。** ウィザードの答えはどこにも残らない。
3. **Sakana はウィザードの選択肢にない。** quick setup は Nous Portal の OAuth。full setup で
   custom provider を手入力することになるが、`key_env` を落とすと Hermes が
   `no-key-required` を送って 401 になる。宣言で書いておくほうが確実。
4. **上書きが怖い。** Hermes は起動時に `config.yaml` を丸ごと書き直す
   （`custom_providers` リストを `providers` マップに正規化し、全デフォルトを展開する）。
   ウィザードを走らせると provider ブロックごと差し替わりうる。

## ウィザードにしかできないこと

**blank slate はツールセットを絞る**（`platform_toolsets.cli` と `agent.disabled_toolsets` を
明示的に書く）。種には無い機能である。

**それでもウィザードは使わない。** 絞りたくなったら、**その2つのキーを
`config/config.yaml` に書けばよい**。宣言で持てるものを対話で作る理由がない。

## 却下した案

- **`make setup` ターゲットだけ残しておく（使わないが、あってもよい）** — `nerdhealth-agent`
  はそうしていて、実際に**踏んだ**。ドキュメントに無いターゲットが Makefile にあると、
  「初回だから走らせるものだろう」と実行されてしまう。**使わないと決めたものは置かない。**
  必要になったら `docker compose --env-file host.env run --rm memex-agent setup` と直接叩けばよい
（`--env-file` を落とすと `VAULT_DIR` が展開できず、compose が「make init を先に実行する」と
誤誘導するエラーで止まる）。
- **ウィザードで初期化してから、その結果を種に取り込む** — 一度きりの生成には便利に見えるが、
  Hermes が展開した 14KB の全デフォルトを git に入れることになる。種は**意図を書いた
  最小の差分**であるべきで、デフォルトの写しを抱えると Hermes の更新に追随できなくなる。
