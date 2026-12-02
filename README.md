Ensure redis is running

1. Create a Source and a story type
2. With the source and story type created above I need to create a new instance of a Story
    story = Story.new(source_id: Source.last.id, story_type: StoryType.last)

    1. Story has a call back after_create :create_text_and_scenes
        ChatGPTClient.generate_story_text gets called to generate the summirzed version of the story where
            I get to decide the length of it.
        ChatGPTClient.generate_scene_images_prompts also gets called to create the prompts and the correct format
            that will be sent to Leonardo. This last step creates a Scene which has its own call back.

    2. When a scene gets created from the step above :create_video_and_audio gets call
        LeonardoClient.generate_scene_video(scene) gets called. Leonardo API will give me gen_id that I will use  in a different job to poll until the video is ready. When is ready the video url will be saved on leonardo_video_url.
        ELevenLabs.create_audio_file also gets called to generate the Audio. This is an attachemnt that will be saved in S3.

    3. When the video and the audio per scene have been completed I will call VideoEditorClient.merge_audio_video
    to merge the records. This will also called CheckMergedAudioVideoGenerationStatusJob which by checking
    if story.scenes_audio_video_merge_completed? will merge all the videos together
## Docker

The whole pipeline (Postgres, Redis, this app + Sidekiq, and `../video_editor`) runs in one container: `docker compose up --build`. See [docker/README.md](docker/README.md).

## Publishing to Instagram, Facebook and TikTok

Finished videos wait in each project's **Approvals** tab. Nothing is posted until you approve it, either now or at a time you pick. One caption goes to every account; it's drafted from the narration and the project's caption style (Settings), and you can edit it.

**One-time Meta setup**

1. The Instagram account must be a professional (Business or Creator) account connected to a Facebook Page.
2. At [developers.facebook.com/apps](https://developers.facebook.com/apps), use or create an app (type "Business") with **Facebook Login for Business**. Add `http://localhost:3000/auth/meta/callback` as a valid OAuth redirect URI.
   Under Facebook Login for Business → **Configurations**, create one (token type: User access token) with `pages_show_list`, `pages_read_engagement`, `pages_manage_posts`, `business_management`, `instagram_basic` and `instagram_content_publish`, and put its ID in `.env` as `META_CONFIG_ID`. (Apps with classic Facebook Login can skip this; the permissions are requested directly.)
3. Your Facebook profile needs a role on the app (admin, developer or tester) and admin access to the Page. While the app is in development mode, that's all; App Review is only needed if other people will connect their own accounts.
4. Put the app's ID and secret (App settings → Basic) in `.env` as `META_APP_ID` and `META_APP_SECRET`, then restart.
5. In the project's **Settings → Social accounts**, click **Connect Facebook and Instagram** and pick the Page and Instagram account.

Publishing uploads the final video to the S3 bucket for a public link. Facebook gets a Reel when the video is 90 seconds or shorter, and a regular Page video when it's longer (Facebook's Reels limit). Instagram posts it as a Reel.

**One-time TikTok setup**

1. At [developers.tiktok.com](https://developers.tiktok.com/), create an app, add **Login Kit** (platform: **Desktop**) and the **Content Posting API**, and request the `user.info.basic`, `video.upload` and `video.publish` scopes.
2. Add `http://localhost:3000/auth/tiktok/callback` as the redirect URI. TikTok only allows `http://localhost` for Desktop apps; web apps need `https`.
3. Put the Client key and Client secret in `.env` as `TIKTOK_CLIENT_KEY` and `TIKTOK_CLIENT_SECRET`, then restart.
4. In the project's **Settings → Social accounts**, click **Connect TikTok**.

Each TikTok account either sends **drafts to the TikTok inbox** (the default: finish and post them in the TikTok app) or **posts directly**. Direct posts need a "who can see it" choice on every approval, and stay private until TikTok audits the app. The video is uploaded to TikTok in chunks; nothing needs to be public.
