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

ActiveRecord::Schema[8.1].define(version: 2026_12_29_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "cars2", id: false, force: :cascade do |t|
    t.string "brand", limit: 255
    t.string "model", limit: 255
    t.string "year", limit: 4
  end

  create_table "cast_members", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "style", null: false
    t.string "name", null: false
    t.jsonb "aliases", default: [], null: false
    t.text "look", null: false
    t.string "portrait_gen_id"
    t.string "portrait_image_id"
    t.string "portrait_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "style", "name"], name: "index_cast_members_on_project_id_and_style_and_name", unique: true
    t.index ["project_id"], name: "index_cast_members_on_project_id"
  end

  create_table "categories", primary_key: "category_id", id: :serial, force: :cascade do |t|
    t.string "category_name", limit: 255
    t.string "description", limit: 255
  end

  create_table "customers", primary_key: "customer_id", id: :serial, force: :cascade do |t|
    t.string "customer_name", limit: 255
    t.string "contact_name", limit: 255
    t.string "address", limit: 255
    t.string "city", limit: 255
    t.string "postal_code", limit: 255
    t.string "country", limit: 255
  end

  create_table "jobs", force: :cascade do |t|
    t.string "gen_id"
    t.string "action_name"
    t.string "class_name"
    t.string "file_path"
    t.integer "status", default: 0
    t.jsonb "params_sent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "motos", id: false, force: :cascade do |t|
    t.string "brand", limit: 255
    t.string "model", limit: 255
    t.integer "year"
  end

  create_table "order_details", primary_key: "order_detail_id", id: :serial, force: :cascade do |t|
    t.integer "order_id"
    t.integer "product_id"
    t.integer "quantity"
  end

  create_table "orders", primary_key: "order_id", id: :serial, force: :cascade do |t|
    t.integer "customer_id"
    t.date "order_date"
  end

  create_table "outro_videos", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "project_id", null: false
    t.index ["project_id"], name: "index_outro_videos_on_project_id"
  end

  create_table "post_targets", force: :cascade do |t|
    t.bigint "post_id", null: false
    t.bigint "social_account_id", null: false
    t.string "status", default: "pending", null: false
    t.string "container_id"
    t.string "external_id"
    t.string "permalink"
    t.text "error"
    t.integer "attempts", default: 0, null: false
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "privacy_level"
    t.string "note"
    t.datetime "scheduled_at"
    t.string "platform_post_id"
    t.datetime "platform_scheduled_for"
    t.string "platform_digest"
    t.index ["post_id", "social_account_id"], name: "index_post_targets_on_post_id_and_social_account_id", unique: true
    t.index ["post_id"], name: "index_post_targets_on_post_id"
    t.index ["scheduled_at"], name: "index_post_targets_on_scheduled_at"
    t.index ["social_account_id"], name: "index_post_targets_on_social_account_id"
  end

  create_table "posts", force: :cascade do |t|
    t.bigint "story_id", null: false
    t.string "status", default: "pending", null: false
    t.text "caption"
    t.string "caption_error"
    t.datetime "scheduled_at"
    t.datetime "approved_at"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "cover_scene_id"
    t.index ["cover_scene_id"], name: "index_posts_on_cover_scene_id"
    t.index ["status", "scheduled_at"], name: "index_posts_on_status_and_scheduled_at"
    t.index ["story_id"], name: "index_posts_on_story_id", unique: true
  end

  create_table "products", primary_key: "product_id", id: :serial, force: :cascade do |t|
    t.string "product_name", limit: 255
    t.integer "category_id"
    t.string "unit", limit: 255
    t.decimal "price", precision: 10, scale: 2
  end

  create_table "projects", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.bigint "default_story_type_id"
    t.string "default_image_generation_model"
    t.string "default_video_generation_model"
    t.boolean "default_auto_produce", default: true, null: false
    t.string "default_voice_id"
    t.bigint "default_outro_video_id"
    t.text "caption_style"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "accent_color"
    t.index ["default_outro_video_id"], name: "index_projects_on_default_outro_video_id"
    t.index ["default_story_type_id"], name: "index_projects_on_default_story_type_id"
    t.index ["slug"], name: "index_projects_on_slug", unique: true
  end

  create_table "scenes", force: :cascade do |t|
    t.text "text"
    t.jsonb "ai_image_prompt"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "story_id"
    t.jsonb "leonardo_gen_ids", default: []
    t.jsonb "images_data", default: []
    t.integer "images_total", default: 0
    t.string "video_gen_id"
    t.string "video_url"
    t.string "merged_audio_video_url"
    t.string "merged_audio_video_gen_id"
    t.string "leonardo_video_gen_id"
    t.string "leonardo_video_url"
    t.integer "image_prompt_rewrite_count", default: 0, null: false
    t.boolean "audio_too_long", default: false, null: false
    t.string "start_frame_gen_id"
    t.string "start_frame_image_id"
    t.string "start_frame_image_type"
    t.jsonb "image_reviews", default: [], null: false
  end

  create_table "social_accounts", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "platform", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.string "username"
    t.string "page_id"
    t.text "access_token"
    t.datetime "token_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "refresh_token"
    t.datetime "refresh_token_expires_at"
    t.string "post_mode", default: "inbox", null: false
    t.jsonb "privacy_options", default: [], null: false
    t.index ["project_id", "platform", "external_id"], name: "idx_on_project_id_platform_external_id_dce77a3c98", unique: true
    t.index ["project_id"], name: "index_social_accounts_on_project_id"
  end

  create_table "social_stories", force: :cascade do |t|
    t.bigint "social_account_id", null: false
    t.string "title", null: false
    t.string "video_path", null: false
    t.datetime "scheduled_at", null: false
    t.string "status", default: "pending", null: false
    t.string "container_id"
    t.string "external_id"
    t.string "permalink"
    t.text "error"
    t.integer "attempts", default: 0, null: false
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["scheduled_at"], name: "index_social_stories_on_scheduled_at"
    t.index ["social_account_id"], name: "index_social_stories_on_social_account_id"
  end

  create_table "sources", force: :cascade do |t|
    t.text "text"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "project_id", null: false
    t.index ["project_id"], name: "index_sources_on_project_id"
  end

  create_table "stories", force: :cascade do |t|
    t.text "text"
    t.bigint "source_id", null: false
    t.bigint "story_type_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "video_gen_id"
    t.string "video_url"
    t.jsonb "characters", default: [], null: false
    t.string "image_generation_model", default: "lucid", null: false
    t.string "image_generation_seed"
    t.string "video_generation_model"
    t.string "character_seed_image_url"
    t.string "character_seed_image_id"
    t.boolean "auto_produce", default: true, null: false
    t.string "queue_state", default: "queued", null: false
    t.datetime "queued_at"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.text "last_error"
    t.index ["queue_state", "queued_at"], name: "index_stories_on_queue_state_and_queued_at"
    t.index ["source_id"], name: "index_stories_on_source_id"
    t.index ["story_type_id"], name: "index_stories_on_story_type_id"
  end

  create_table "story_types", force: :cascade do |t|
    t.string "name", null: false
    t.text "story_prompt_text", null: false
    t.text "scenes_json_prompts", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "scene_text_min_chars", default: 70, null: false
    t.integer "scene_text_max_chars", default: 100, null: false
    t.integer "image_width", null: false
    t.integer "image_height", null: false
    t.integer "output_width", null: false
    t.integer "output_height", null: false
    t.string "voice_id", default: "HIGUfNOdjuWQwwapnTRW", null: false
    t.text "visual_style"
    t.bigint "outro_video_id"
    t.jsonb "brand_assets", default: {}, null: false
    t.jsonb "cast", default: [], null: false
    t.boolean "extend_cast", default: false, null: false
    t.jsonb "render_settings", default: {}, null: false
    t.bigint "project_id", null: false
    t.string "cast_style"
    t.jsonb "style_reference_ids", default: [], null: false
    t.index ["outro_video_id"], name: "index_story_types_on_outro_video_id"
    t.index ["project_id"], name: "index_story_types_on_project_id"
  end

  create_table "testproducts", primary_key: "testproduct_id", id: :serial, force: :cascade do |t|
    t.string "product_name", limit: 255
    t.integer "category_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.string "email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "cast_members", "projects"
  add_foreign_key "outro_videos", "projects"
  add_foreign_key "post_targets", "posts", on_delete: :cascade
  add_foreign_key "post_targets", "social_accounts", on_delete: :cascade
  add_foreign_key "posts", "scenes", column: "cover_scene_id", on_delete: :nullify
  add_foreign_key "posts", "stories"
  add_foreign_key "projects", "outro_videos", column: "default_outro_video_id", on_delete: :nullify
  add_foreign_key "projects", "story_types", column: "default_story_type_id", on_delete: :nullify
  add_foreign_key "social_accounts", "projects"
  add_foreign_key "social_stories", "social_accounts"
  add_foreign_key "sources", "projects"
  add_foreign_key "stories", "sources"
  add_foreign_key "stories", "story_types"
  add_foreign_key "story_types", "outro_videos"
  add_foreign_key "story_types", "projects"
end
