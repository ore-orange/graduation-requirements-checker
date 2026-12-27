# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_27_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "courses", force: :cascade do |t|
    t.string "course_number"
    t.string "name", null: false
    t.integer "credits"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "year"
    t.string "semester"
    t.string "lecture_code"
    t.string "requirement_type"
    t.integer "grade_years", default: [], null: false, array: true
    t.string "weekday"
    t.string "periods"
    t.string "term_type"
    t.bigint "department_id"
    t.bigint "owner_student_id"
    t.index ["course_number"], name: "index_courses_on_course_number"
    t.index ["department_id"], name: "index_courses_on_department_id"
    t.index ["owner_student_id"], name: "index_courses_on_owner_student_id"
    t.index ["year", "semester", "lecture_code"], name: "index_courses_on_year_and_semester_and_lecture_code", unique: true, where: "(lecture_code IS NOT NULL)"
    t.check_constraint "credits::numeric >= 0::numeric", name: "courses_nonnegative_credits"
    t.check_constraint "lecture_code IS NULL AND semester IS NULL OR lecture_code IS NOT NULL AND semester IS NOT NULL", name: "courses_offering_pair"
    t.check_constraint "requirement_type IS NULL OR (requirement_type::text = ANY (ARRAY['必修'::character varying::text, '選択'::character varying::text]))", name: "courses_requirement_type"
    t.check_constraint "semester IS NULL OR (semester::text = ANY (ARRAY['前期'::character varying::text, '後期'::character varying::text]))", name: "courses_semester"
    t.check_constraint "year IS NULL OR year >= 1 AND year <= 9999", name: "courses_year_range"
  end

  create_table "departments", force: :cascade do |t|
    t.bigint "faculty_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["faculty_id", "name"], name: "index_departments_on_faculty_id_and_name", unique: true
    t.index ["faculty_id"], name: "index_departments_on_faculty_id"
  end

  create_table "faculties", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_faculties_on_name", unique: true
  end

  create_table "planned_courses", force: :cascade do |t|
    t.bigint "student_id", null: false
    t.bigint "course_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "academic_year", null: false
    t.string "semester", null: false
    t.bigint "requirement_node_id"
    t.index ["course_id"], name: "index_planned_courses_on_course_id"
    t.index ["requirement_node_id"], name: "index_planned_courses_on_requirement_node_id"
    t.index ["student_id", "course_id"], name: "index_planned_courses_on_student_id_and_course_id", unique: true
    t.index ["student_id"], name: "index_planned_courses_on_student_id"
    t.check_constraint "academic_year >= 1 AND academic_year <= 9999", name: "planned_courses_year_range"
    t.check_constraint "semester::text = ANY (ARRAY['前期'::character varying::text, '後期'::character varying::text])", name: "planned_courses_semester"
  end

  create_table "programs", force: :cascade do |t|
    t.bigint "department_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "curriculum_slug"
    t.index ["department_id", "name"], name: "index_programs_on_department_id_and_name", unique: true
    t.index ["department_id"], name: "index_programs_on_department_id"
  end

  create_table "requirement_nodes", force: :cascade do |t|
    t.bigint "requirement_set_id", null: false
    t.bigint "parent_id"
    t.string "name", null: false
    t.integer "required_credits"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "max_credits"
    t.index ["parent_id"], name: "index_requirement_nodes_on_parent_id"
    t.index ["requirement_set_id"], name: "index_requirement_nodes_on_requirement_set_id"
  end

  create_table "requirement_sets", force: :cascade do |t|
    t.bigint "program_id", null: false
    t.integer "admission_year", null: false
    t.integer "required_credits"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["program_id", "admission_year"], name: "index_requirement_sets_on_program_id_and_admission_year", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "student_courses", force: :cascade do |t|
    t.bigint "student_id", null: false
    t.bigint "course_id", null: false
    t.integer "academic_year", null: false
    t.string "semester"
    t.string "grade"
    t.decimal "credits_earned", precision: 5, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "enrollment_status", default: "unknown", null: false
    t.boolean "approval_confirmed"
    t.bigint "requirement_node_id"
    t.index ["course_id"], name: "index_student_courses_on_course_id"
    t.index ["requirement_node_id"], name: "index_student_courses_on_requirement_node_id"
    t.index ["student_id", "academic_year"], name: "index_student_courses_on_student_id_and_academic_year"
    t.index ["student_id"], name: "index_student_courses_on_student_id"
    t.check_constraint "academic_year >= 1 AND academic_year <= 9999", name: "student_courses_year_range"
    t.check_constraint "credits_earned >= 0::numeric", name: "student_courses_nonnegative_credits"
    t.check_constraint "enrollment_status::text = ANY (ARRAY['completed'::character varying::text, 'registered'::character varying::text, 'in_progress'::character varying::text, 'failed'::character varying::text, 'unknown'::character varying::text])", name: "student_courses_enrollment_status"
  end

  create_table "student_program_assignments", force: :cascade do |t|
    t.bigint "student_id", null: false
    t.bigint "program_id", null: false
    t.string "status", null: false
    t.datetime "assigned_at"
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["program_id"], name: "index_student_program_assignments_on_program_id"
    t.index ["student_id", "assigned_at"], name: "idx_on_student_id_assigned_at_63a6b616de"
    t.index ["student_id"], name: "index_student_program_assignments_on_student_id"
    t.check_constraint "ended_at IS NULL OR assigned_at IS NOT NULL AND ended_at >= assigned_at", name: "student_program_assignments_chronology"
  end

  create_table "students", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "admission_year", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "program_id", null: false
    t.index ["program_id", "admission_year"], name: "index_students_on_program_id_and_admission_year"
    t.index ["program_id"], name: "index_students_on_program_id"
    t.index ["user_id"], name: "index_students_on_user_id", unique: true
    t.check_constraint "admission_year >= 1 AND admission_year <= 9999", name: "students_admission_year_range"
  end

  create_table "timetable_upload_rows", force: :cascade do |t|
    t.bigint "timetable_upload_id", null: false
    t.integer "position", null: false
    t.string "lecture_code"
    t.string "course_number"
    t.string "name"
    t.string "credits"
    t.string "requirement_type"
    t.string "grade_text"
    t.string "weekday"
    t.string "period_text"
    t.string "term_type"
    t.text "note"
    t.string "review_reason"
    t.boolean "confirmed", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "added_by_hand", default: false, null: false
    t.index ["timetable_upload_id", "position"], name: "idx_on_timetable_upload_id_position_b91dfae42d", unique: true
    t.index ["timetable_upload_id"], name: "index_timetable_upload_rows_on_timetable_upload_id"
  end

  create_table "timetable_uploads", force: :cascade do |t|
    t.string "semester", null: false
    t.string "source_filename"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "year", null: false
    t.bigint "department_id"
    t.index ["department_id"], name: "index_timetable_uploads_on_department_id"
    t.check_constraint "semester::text = ANY (ARRAY['前期'::character varying::text, '後期'::character varying::text])", name: "timetable_uploads_semester"
    t.check_constraint "year >= 1 AND year <= 9999", name: "timetable_uploads_year_range"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "password_digest"
    t.string "google_uid"
    t.boolean "admin", default: false, null: false
    t.index "lower((email)::text)", name: "index_users_on_lower_email", unique: true
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true
  end

  add_foreign_key "courses", "departments"
  add_foreign_key "courses", "students", column: "owner_student_id", on_delete: :cascade
  add_foreign_key "departments", "faculties"
  add_foreign_key "planned_courses", "courses"
  add_foreign_key "planned_courses", "requirement_nodes", on_delete: :nullify
  add_foreign_key "planned_courses", "students"
  add_foreign_key "programs", "departments"
  add_foreign_key "requirement_nodes", "requirement_nodes", column: "parent_id"
  add_foreign_key "requirement_nodes", "requirement_sets"
  add_foreign_key "requirement_sets", "programs"
  add_foreign_key "sessions", "users"
  add_foreign_key "student_courses", "courses"
  add_foreign_key "student_courses", "requirement_nodes", on_delete: :nullify
  add_foreign_key "student_courses", "students"
  add_foreign_key "student_program_assignments", "programs"
  add_foreign_key "student_program_assignments", "students"
  add_foreign_key "students", "programs"
  add_foreign_key "students", "users"
  add_foreign_key "timetable_upload_rows", "timetable_uploads"
  add_foreign_key "timetable_uploads", "departments"
end
