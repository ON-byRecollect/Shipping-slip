# のべるん スマホ版 保管庫（2026-12-14 運用終了）

このブランチ `archive/phone-app-2026-12` は、運用を終了したスマホ版（GitHub Pages で公開していた単一HTMLアプリ）の**最後の完全な版**を保管するためのもの。将来スマホ版を作り直すときの原典はここから取る。

## 終了の経緯
- PC版（Muse Space「のべるん for Mac」slug: `noberun`）をスマホでも使えるレイアウトにし、テスト運用で問題ないことを確認したため、2アプリ併用による情報のずれを避けて、スマホ版の運用を終了した。
- main の公開ページ `shipping-check-v8q2m9z4x.html` は「終了のお知らせ」画面に差し替えた（ログイン・同期なし）。それ以外のファイルは main にもそのまま残っている。
- 保管した版：main のコミット `80c73b2` と同じ内容（`APP_VERSION = '2026.12.05-1'`）。

## 中身
- `shipping-check-v8q2m9z4x.html` … アプリ本体（HTML＋素のJavaScript、ビルド不要）
- `manifest.webmanifest`・`noverun-icon-v2.png`・`icon.png` … ホーム画面アプリ用
- `vendor/pdfjs-3.11.174/` … 設定資料PDFの表示用（PDF.js）
- `noverun-mac-preview.html`・`preview/` … Mac向けの見た目の試作ページ
- `supabase-*.sql` … 共有DB（Supabase）に実行したSQLの控え
- `docs/data-contract-v1.md`・`docs/data-contract-v2.md` … 両アプリのデータ契約書（v2 が最新）
- `docs/muse/` … Muse に渡した指示書の控え

## データの保存先（Supabase・PC版が現役で使用中。触らないこと）
- プロジェクト：`https://olnbxdfqzjjnigjlsazj.supabase.co`（Supabase 上の名前「inventory-db」）
- テーブル `novel_works`（作品）・`novel_work_history`（履歴）、関数 `save_work`・`delete_work`・`prune_work_history`、Storage バケット `novel-materials`（設定資料PDF）、ログインアカウント（Supabase Auth）。
- スマホ版はこれらを PC版と共用していた。スマホ版専用の物は Supabase にない。

## 作り直すときの手順（目安）
1. このブランチの `shipping-check-v8q2m9z4x.html` を main に戻す（または新しい場所に置く）。
2. `APP_VERSION` を新しい日付に上げる（終了画面より新しい値にすると、ホーム画面に残っている端末も自動で切り替わる）。
3. その時点の契約書と PC版の保存の仕組み（`save_work` の呼び出し規約など）が変わっていないか確認し、合わせる。
