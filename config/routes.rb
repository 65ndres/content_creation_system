require "sidekiq/web"

Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  if Rails.env.development?
    mount Sidekiq::Web => "/sidekiq"
  elsif ENV["SIDEKIQ_WEB_USER"].present? && ENV["SIDEKIQ_WEB_PASSWORD"].present?
    sidekiq_app = Rack::Builder.new do
      use Rack::Auth::Basic, "Sidekiq" do |username, password|
        ActiveSupport::SecurityUtils.secure_compare(username, ENV["SIDEKIQ_WEB_USER"]) &
          ActiveSupport::SecurityUtils.secure_compare(password, ENV["SIDEKIQ_WEB_PASSWORD"])
      end
      run Sidekiq::Web
    end
    mount sidekiq_app => "/sidekiq"
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "projects#home"
  resources :projects, only: [ :index, :create ]

  # Every studio page lives under its project, e.g. /projects/promesas/stories.
  # Controllers fill :project in from the current page (see ProjectScoped), so
  # helpers like stories_path need no argument there.
  scope "projects/:project", constraints: { project: /[a-z0-9-]+/ } do
    get "settings", to: "projects#edit", as: :project_settings
    post "settings", to: "projects#update", as: :update_project_settings

    get "stories", to: "dashboard#index", as: :stories
    get "stories/new", to: "dashboard#new", as: :new_story
    post "stories", to: "dashboard#create", as: :create_story
    get "stories/:id", to: "dashboard#show", as: :story
    post "stories/:id/generate_videos", to: "dashboard#generate_videos", as: :generate_story_videos
    post "stories/:id/create_video", to: "dashboard#create_video", as: :create_story_video
    post "stories/:id/cancel", to: "dashboard#cancel_in_queue", as: :cancel_story
    post "stories/:id/retry", to: "dashboard#retry_in_queue", as: :retry_story
    post "stories/:id/rebuild_scene_videos", to: "dashboard#rebuild_scene_videos", as: :rebuild_story_scene_videos
    post "stories/:story_id/scenes/:id/rewrite_prompt", to: "scenes#rewrite_prompt", as: :rewrite_story_scene
    post "stories/:story_id/scenes/:id/generate_video", to: "scenes#generate_video", as: :generate_story_scene_video
    post "stories/:story_id/scenes/:id/regenerate_video", to: "scenes#regenerate_video", as: :regenerate_story_scene_video
    post "stories/:story_id/scenes/:id/regenerate_audio", to: "scenes#regenerate_audio", as: :regenerate_story_scene_audio

    get "sources/new", to: "dashboard#new_source", as: :new_source
    post "sources/generate", to: "sources#generate", as: :generate_source
    get "sources/verse_of_the_day", to: "sources#verse_of_the_day", as: :verse_of_the_day_source
    get "sources", to: "sources#index", as: :sources
    post "sources", to: "sources#create"

    get "verse_video", to: "verse_videos#new", as: :verse_video
    post "verse_video", to: "verse_videos#create", as: :create_verse_video

    get "story_types/new", to: "dashboard#new_story_type", as: :new_story_type
    post "story_types/generate", to: "story_types#generate", as: :generate_story_type
    resources :story_types, only: [ :index, :show, :create ]
    # POST, like the other dashboard actions: api_only mode has no _method override.
    post "story_types/:id/outro", to: "story_types#update_outro", as: :story_type_outro

    resources :outro_videos, only: [ :index, :create ]
    # POST for updates too: api_only mode has no _method override.
    resources :cast_members, path: "cast", only: [ :index, :create ]
    post "cast/:id", to: "cast_members#update", as: :cast_member
    post "cast/:id/portrait", to: "cast_members#portrait", as: :cast_member_portrait

    # Social accounts (Settings) and the Approvals queue.
    post "social/meta/connect", to: "meta_oauth#start", as: :connect_meta
    get "social/meta/pick", to: "meta_oauth#pick", as: :pick_meta_accounts
    post "social/meta/link", to: "meta_oauth#link", as: :link_meta_accounts
    post "social_accounts/:id/remove", to: "meta_oauth#remove", as: :remove_social_account
    post "social/tiktok/connect", to: "tiktok_oauth#start", as: :connect_tiktok
    post "social_accounts/:id/mode", to: "tiktok_oauth#update_mode", as: :social_account_mode

    get "approvals", to: "approvals#index", as: :approvals
    get "calendar", to: "calendar#show", as: :calendar
    post "calendar/targets/:id/move", to: "calendar#move", as: :move_post_target
    post "calendar/posts/:id/schedule", to: "calendar#schedule", as: :calendar_schedule_post
    get "posts/:id/edit", to: "calendar#edit", as: :edit_post
    post "posts/:id", to: "calendar#update", as: :update_post
    post "posts/:id/calendar_unschedule", to: "calendar#unschedule", as: :calendar_unschedule_post
    post "stories/:story_id/post", to: "approvals#draft", as: :draft_story_post
    post "posts/:id/approve", to: "approvals#approve", as: :approve_post
    post "posts/:id/decline", to: "approvals#decline", as: :decline_post
    post "posts/:id/unschedule", to: "approvals#unschedule", as: :unschedule_post
    post "posts/:id/caption", to: "approvals#redraft_caption", as: :redraft_post_caption
    post "post_targets/:id/retry", to: "approvals#retry_target", as: :retry_post_target
  end

  # Facebook Login sends people back here (one fixed URL for every project).
  get "auth/meta/callback", to: "meta_oauth#callback", as: :meta_callback
  get "auth/tiktok/callback", to: "tiktok_oauth#callback", as: :tiktok_callback

  # Video files written by video_editor; story and scene ids are global.
  get "media/scenes/:id/:kind", to: "media#scene", as: :scene_media, constraints: { kind: /video|merged/ }
  get "media/stories/:id/video", to: "media#story", as: :story_media
end
