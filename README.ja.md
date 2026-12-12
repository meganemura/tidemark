# tidemark

デプロイ中は新旧のコードが並行して動きます。
デプロイ後も、古いコードがキューに入れたジョブや、保存したキャッシュの項目、Cookie が残ります。
tidemark は Rails アプリが書き込むデータをバージョンごとに記録し、旧版のデータを新版で読み取れるか、新版のデータを旧版で読み取れるかを確認します。

次の例は、`test/fixtures/bakery` にある架空のパン屋のアプリで、旧版が書き込んだデータを新版で読み取った結果です。

```text
$ tidemark check ../base/tmp/tidemark tmp/tidemark
broken   cache   loaf/*                                   reading the entry raises TypeError: struct Loaf not compatible (struct size differs)
broken   job     BakeJob                                  perform does not take these arguments: keyword oven: missing
broken   job     CleanJob                                 no job class CleanJob: the job fails on every attempt
broken   job     WrapJob                                  perform does not take these arguments: unknown keyword "gift"
changed  cache   order/*                                  the entry loads, but this version writes {"Hash":{},"ColonStrings":{":gift":"false"}}, not {"Hash":{":gift":"false"},"ColonStrings":{}}; old values reach code that expects the new shape
changed  cache   stock/*                                  the entry loads, but this version writes {"Hash":{"1":"false"},"IntegerKeys":{}}, not {"Hash":{},"IntegerKeys":{"1":"false"}}; old values reach code that expects the new shape
changed  cookie  customer_*                               the cookie reads, but this version writes {"Hash":{"since":"Integer","token":"String"}}, not "String"
changed  job     PackJob                                  perform takes them, but this version enqueues {"Array":[{"Hash":{},"ColonStrings":{":gift":"false"}}]}, not {"Array":[{"Hash":{":gift":"false"},"ColonStrings":{}}]}
miss     cache   crumb/*                                  the entry does not load (undefined class/module Crumb), so every old entry is computed again after the deploy
unread   cookie  theme                                    this version never reads this cookie
ok       cookie  newsletter                               the cookie reads with the shape this version writes
ok       cookie  pickup                                   the cookie reads with the shape this version writes
ok       cookie  wholesale                                the cookie reads with the shape this version writes
13 records: 4 broken, 4 changed, 1 miss, 1 unread, 3 ok
```

どれも 1 つの版のテストの中では起きません。
デプロイと同じく、片方の版が書き、もう片方の版が読んだときに起きます。

## 検査対象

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

ハッシュの形では、シンボルの `:gift` は `Hash` に、文字列の `":gift"` は `ColonStrings` に入ります。
整数の `1` は `IntegerKeys` に、文字列の `"1"` は `Hash` に入ります。
`"1"` があり、整数キーがない場合は、`IntegerKeys` が空になります。
更新後は、台帳と比較する前に現在のテストをもう一度記録してください。
最初の `keep` では、コロンで始まるキーや整数と同じ表記のキーを含む旧形式の形が引退扱いになり、新しい形が追加されます。
検査時には、保存したバイト列から元のキーを読み取れます。
旧版で異なる書き込みを 1 件にまとめていた場合、残らなかった例を復元するには、その版で再び記録する必要があります。

## 使い方

tidemark を test グループに入れ、テストヘルパーに 1 行足します。

```ruby
# Gemfile
gem "tidemark", group: :test, require: false
```

```ruby
# test/test_helper.rb の require "rails/test_help" のあと
require "tidemark/record" if ENV["TIDEMARK_RECORD"]
```

### PR ごとに更新する台帳

リポジトリの `.tidemark/` が台帳です。
アプリがこれまでに書いたすべての形を、形ごとに 1 ファイルで持ちます。
PR ごとに、自分のテストを記録し、台帳のすべての形を自分のコードで読み、記録を台帳に足します。

```sh
TIDEMARK_RECORD=tmp/tidemark bin/rails test
tidemark check .tidemark tmp/tidemark   # この版が、アプリが前に書いたすべての形を読む
tidemark keep tmp/tidemark              # .tidemark/ を PR に含めてコミットする
```

CI では `tidemark keep tmp/tidemark --frozen` を使います。
PR が台帳をコミットしていないと失敗します。

テストが書かなくなった形は消しません。
`keep` は引退の印を付け、check はそのあとも読みます。
すでにデプロイしたコードが書いたかもしれないからです。
引退してから寿命が過ぎると消します。
寿命はジョブが 30 日、キャッシュが 14 日(`expires_in` のほうが短ければそちら)、クッキーが 400 日(ブラウザーが残す最長)です。
`--lifetime job=7,cache=1,cookie=30` で日数を変えられます。
わざと読むのをやめる形は、PR でそのファイルを消します。
レビューする人に見えるようにするためです。

台帳はデプロイでなく PR で進みます。
デプロイの前に、ある PR が書いて次の PR がやめた形も確かめます。
デプロイの仕組みに手を入れずに済む代わりの、余分な検出です。

署名・暗号化したクッキーは、署名する前の形で台帳に残します。
check は自分のアプリの秘密鍵で署名し直します。
そのため、ある機械で作った台帳を別の機械でも読めます。

### 新版が書き込んだデータを旧版で読み取る

デプロイの間は、古いプロセスが新しいプロセスの書いたジョブやクッキーを読むことがあります。
前の版のコードで確かめます。

```sh
git worktree add ../base origin/main
(cd ../base && tidemark check ../head/tmp/tidemark)
```

`check` の 2 つ目のフォルダーは省けます。
渡すと、形を比べ、読む側の版が読むキーとクッキーが分かります。

## できないこと

- テストが書かないものは記録されません。
- Sidekiq の素のジョブ(`include Sidekiq::Job`)はまだ記録しません。
- キャッシュはアプリのキャッシュ形式の既定の coder で読みます。store に独自の coder を設定していても、まだその coder では読みません。
