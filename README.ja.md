# tidemark

デプロイの間は、古いコードと新しいコードが並んで動きます。
デプロイのあとには、古いコードが書いたものが残ります。積まれたジョブ、キャッシュ、クッキーです。
tidemark は、Rails アプリの版ごとに書いたものを残し、次の版がまだ読めるかを確かめます。
古い版が新しい版の書いたものを読めるかも確かめます。

Rails アプリへの見本の変更での出力です(一部を省いています)。

```text
$ tidemark check .tidemark/base .tidemark/head
broken   cache   ranking/*/*/mean                         reading the entry raises TypeError: struct Ranking::Row not compatible (struct size differs)
broken   job     PruneEventsJob (recurring:prune_events)  no job class PruneEventsJob: the job fails on every attempt
broken   job     RoomSummaryJob                           perform does not take these arguments: keyword final_only: missing
changed  cookie  participant_*                            the cookie reads, but this version writes {"Hash":{"since":"Integer","token":"String"}}, not "String"
ok       cookie  _app_session                             the cookie reads with the shape this version writes
5 records: 3 broken, 1 changed, 1 ok
```

この変更のテストは通っていました。
上の行はどれも、デプロイのあとに本番でだけ壊れます。

## 確かめるもの

| 置き場 | 記録するところ | 読み方 |
| --- | --- | --- |
| Active Job(アダプターは問わない) | `enqueue.active_job` と `config/recurring.yml` | `ActiveJob::Base.deserialize` と `ActiveJob::Arguments.deserialize` のあと、呼ばずに `perform` の引数と照らします。`config/queue.yml` にそのキューの worker がいるかも見ます |
| キャッシュ | `ActiveSupport::Cache::Store#write`。アプリのキャッシュ形式の既定の coder で書き出します | store の `deserialize_entry` と `Entry#value` |
| クッキー(セッションも含む) | 署名・暗号化したあとのクッキーの jar | リクエストのクッキーの jar |

記録ごとに判定を 1 つ出します。

- `broken`: 読むと例外が出ます。またはジョブが毎回失敗します。
- `changed`: 読めますが、読む側の版は別の形で書きます。古い値が、新しい形を前提にしたコードに届きます。
- `miss`: 読めず、Rails が黙って捨てます。キャッシュならデプロイのあとに全部計算し直しです。クッキーなら、それを持つ人が忘れられます。
- `unread`: 読む側の版はそのキーやクッキーを読みません。
- `ok`

`broken`・`changed`・`miss` があるとコマンドは 1 で終わります。

形とは値のクラスとキーのことで、値そのものは残しません。
名前に入った ID は外します。`participant_K7Q2` は `participant_*` になります。

## 使い方

tidemark を test グループに入れ、テストヘルパーに 1 行足します。

```ruby
# test/test_helper.rb の require "rails/test_help" のあと
require "tidemark/record" if ENV["TIDEMARK_RECORD"]
```

それぞれの版を自分のテストで記録し、両向きで確かめます。

```sh
git worktree add ../base origin/main
(cd ../base && TIDEMARK_RECORD=$PWD/../head/.tidemark/base bin/rails test)
TIDEMARK_RECORD=.tidemark/head bin/rails test

tidemark check .tidemark/base .tidemark/head                  # 新しいコードが、古いコードの書いたものを読む
(cd ../base && tidemark check ../head/.tidemark/head ../head/.tidemark/base)  # 古いコードが、新しいコードの書いたものを読む
```

2 つ目のフォルダーは省けます。
渡すと、形を比べ、読む側の版が読むキーとクッキーが分かります。
署名・暗号化したクッキーには、本番と同じく、両方のチェックアウトで同じ `secret_key_base` が要ります。
テストでは `tmp/local_secret.txt` を写してください。

## できないこと

- テストが書かないものは記録されません。
- Sidekiq の素のジョブ(`include Sidekiq::Job`)はまだ記録しません。
- キャッシュはアプリのキャッシュ形式の既定の coder で読みます。store に独自の coder を設定していても、まだその coder では読みません。
- tidemark は 2 つの版を比べます。ジョブ・キャッシュ・クッキーが生きている間、さらに古い版の記録まで残すことはまだしません。
