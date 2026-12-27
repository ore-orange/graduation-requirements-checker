# DB設計と実装状況

## 初期状態（DB設計前の記録）

Ruby 3.4.13 / Rails 8.1.4 / Active Record / pg、Docker ComposeのPostgreSQL 17。
初期schema.rbはversion: 0で業務テーブルなし。既存ModelはApplicationRecordのみ。
DB設計書・ER図、卒業要件JSON、判定ロジックは存在しなかった。
既存テストはHomeControllerとヘルスチェックのシステムテスト。
本番にはSolid Cache / Queue / Cableの別DB設定・各schema.rbがある。
ローカル開発DBのMigration状態にはversion 000のNO FILE行も存在する。
元の空schema.rb（version: 0）のロード由来と考えられるが、既存履歴を尊重して削除していない。

## 採用したモデル

すべてRails標準のbigint主キーとtimestamps。大学側の番号をPKに使わない。

```mermaid
erDiagram
  users ||--o| students : has
  faculties ||--o{ departments : has
  departments ||--o{ programs : has
  programs ||--o{ students : current_program
  students ||--o{ student_courses : attempts
  courses ||--o{ student_courses : refers_to
  students ||--o{ student_program_assignments : history
  programs ||--o{ student_program_assignments : refers_to
  students ||--o{ planned_courses : future_plan
  courses ||--o{ planned_courses : refers_to
  departments ||--o{ courses : offered_by
  departments ||--o{ timetable_uploads : imported_for
```

| テーブル | 内容・制約 |
| --- | --- |
| users | email必須、strip/downcaseで正規化、lower(email)に一意index。admin（既定false）が立っている利用者だけが管理画面（/admin/*）を使える |
| faculties | name必須・一意。講義の分類に使う選択肢の元なので、db/seeds.rbで作る |
| departments | faculty必須、name必須。名前は学部内で一意。db/seeds/academic_organizations.rbが持つ一覧から作る |
| programs | department必須、name必須 |
| students | user必須・一意、program必須（現在所属コース。学科・学部はprograms.department_idからたどる）、admission_year必須 |
| courses | 授業時間配当表の開講1件。行を作るのは講義登録（配当表の取り込み）だけで、便覧からは作らない。name必須、course_number任意・非一意、credits任意。year（開講年度。暦の年ではなく年度で、2026年度の後期も2026）/semester（前期・後期）/lecture_code/department（開講学科。学部はdepartments.faculty_idからたどる）を持ち、講義コードは年度・学期の中で一意。受講年次（整数配列）は任意。必修か選択かは入学年度ごとの便覧で決まるので持たない。曜日・時限・開講区分（1Q・2Q・半年・集中）は使い道が無いので持たない。以前に便覧や自由入力から作られた、開講の列がすべて空の行が残っていることがあり、year/departmentはそのためNULL可だが、取り込みの画面では必須。開講の列が半端に埋まらないことはcourses_offering_pair（lecture_codeとsemesterは同時に有るか無い）で示す |
| student_courses | student/course/academic_year必須。enrollment_statusはcompleted/registered/in_progress/failed/unknown。semester/grade/credits_earnedはNULL可、approval_confirmedは三値 |
| student_program_assignments | student/program/status必須、assigned_at/ended_at任意 |
| planned_courses | student/course必須、組み合わせは一意。将来科目の一覧として保存し、年度・学期を持たない |
| timetable_uploads / timetable_upload_rows | 講義データ登録画面でアップロードしたPDFの確認待ちデータ。year（年度）とdepartment（開講学科）はsemesterと同じく必須で、アップロードのモーダルで人が選ぶ。値はPDFの表記のまま文字列で持ち、確認済みの行だけを保存時にcoursesへ入れ、保存または破棄で消える。PDF本体は保存しない。保存できるのは人が確認済みにした行だけ。講義の同一性は年度・学期・講義コードで決まるので、既存の科目に紐づけるかどうかを人に選ばせる仕組みは持たない。pdf_page・pdf_yは行がPDFのどこにあるか（ページ番号と、ページの高さに対する割合）で、確認画面のスクロールの連動に使う。手で追加した行では空 |

外部キーにカスケード削除は指定せず、Modelも履歴がある親のdestroyを拒否する。
データの削除・退会・保持期間は別途仕様が必要。個人情報を永続保持する方針ではない。
入学年度・履修年度は1〜9999の整数。科目の単位(courses.credits)は整数、履修で得た単位(credits_earned)はdecimal(5,2)。いずれも負数禁止。既知の値のみ入力する。
日付は終了日時を設定する場合、開始日時があり終了が開始以降であることを検証する。

## 科目・履修の同一性

- 科目名や番号は同一性の根拠にしない。マスタは独自IDで参照する。
- course_numberは検索用の代表番号。同名・同番号の別科目も許容する。
- 同一科目の複数講義コード・年度別番号は今回のマスタで完全には管理しない。
  実データ入手後、科目IDに紐づく識別子履歴を追加できる。
- 再履修は別のstudent_courses行。student/course/year/semesterも一意にはしない。
  同じ年度・学期の複数履修も許容し、重複入力防止は将来の入力画面で扱う。
  成績表の取り込みは、成績表に載っている科目については成績表を正本とし、同じ科目の古いcompleted行（とregistered・in_progress行）を片付ける。failed・unknown行は触らない。
- creditsは参考値、credits_earnedはその履修で実際に得た単位。
  マスタ更新は過去のcredits_earnedを書き換えない。
  NULL（未確定）と0（単位取得なし）を区別する。
- 講義（授業時間配当表の1行）の同一性は年度・学期・講義コードで決まる。同じ科目が学期ごと・年度ごとに別の行になる。再取り込みは同じキーの行の更新になる。
- 履修履歴・履修計画は、講義登録された開講の行を参照する。履修計画で選べるのは、便覧で選べる科目のうち講義登録されているものだけで、開講がいくつもあればいちばん新しい年度の行を指す。
- 同じ科目が年度・学期ごとに別の行になるので、同じ科目かどうかは行のidではなくcourse_numberの一致で見る。
- 判定はcourse_numberで便覧の科目と照合し、同一科目の重複を一度だけ算入する。修得単位が競合する再履修や、同等科目の未確認の組合せは「要確認」とし、勝手に最新・最大の記録を採用しない。
- 既存履修行の状態はunknownを既定とし、成績文字列・NULL・年度だけから修得済みや予定とは推測しない。既に修得した科目を将来計画へ重ねても単位は増やさない。

## 所属・配属

配属未確定ならassignment行なしで学生を登録できる。
未確定候補を記録する場合も日時NULLを許容するが、statusの正式な語彙は未定義。
配属変更時は旧行の終了日時を記録して新行を追加できる。複数所属も禁止しない。
statusは文字列（enum未導入）。実際の入力画面を実装する際に語彙・変更操作を確定する。
転学科はstudents.department_idの更新で表現できるが、学科の履歴そのものは未実装。
変更履歴が必要になった時にstudent_department_assignments等を追加する。
過去配属は保存するため、現在学科と過去プログラムの学科の一致は強制しない。

## 卒業要件

年度別分類テーブルは追加しない。CurriculumRepositoryがJSONオブジェクトを返す。
データ形式・エラー契約は[config/curricula/README.md](../config/curricula/README.md)。
2024年度の一次資料で確認した科目をJSONに保存し、明示的なseedでCourseへ登録する。学生の履修データは利用者ごとに登録する。判定テスト用の人工データはtest/fixtures/files/sample_enrollments.jsonに置く。未確認の数値はNULLと確認理由を保持し、架空の要件を作らない。
GraduationAssessmentが実績・見込みの両方を副作用なしで評価する。要件のJSON Schema、JSONB保存、他年度・コースへの合成は導入していない。

## 安全性

database_safety.rbは開発/テストの接続先をローカルhostと固定DB名に限定する。
db:prepareは両環境を使うためdevelopment起動時にもtestの設定を検査する。
Dockerのdb、localhost、127.0.0.1、::1以外のDBは開発/テストでは使えない。
既存CIのDATABASE_URL（ローカルホスト、DB名なし）も利用可能。
本番は4つの接続URLを必須とし、SSLを必須とする。構成集約は承認待ち。

ログのパラメータフィルターに成績・修得単位・履修情報・DB URLを追加した。
ログイン中の利用者に紐づく学生の履修読出しと、その学生に属する将来計画だけの追加・削除を提供する。利用者指定のstudent_idでは切り替えず、他学生の計画IDによる削除も拒否する。
認証はGoogleアカウントによるログイン（既定で通すのは@ie.u-ryukyu.ac.jpと@gmail.com）。確認済みのメールアドレスのドメインだけを根拠に判定し、hdパラメータは信用しない。ComposeはWebポートをloopbackへ公開する。
SQL debugログ、バックアップ、エラー監視にも機密情報が含まれ得る。
Supabase Data APIの公開対策は[接続手順](supabase.md)を参照。
