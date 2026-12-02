class ScenesController < ActionController::Base
  include ProjectScoped

  def rewrite_prompt
    scene = find_story_scene
    return redirect_to stories_path unless scene

    LeonardoClient.rewrite_blocked_scene_prompts(
      scene,
      instruction: params[:instruction],
      force: true
    )
    redirect_to story_path(scene.story_id)
  end

  def generate_video
    scene = find_story_scene
    return redirect_to stories_path unless scene

    scene.apply_prompt_text!(params[:prompt])
    scene.save if scene.changed?
    scene.enqueue_leonardo_generation!
    redirect_to story_path(scene.story_id)
  end

  def regenerate_video
    scene = find_story_scene
    return redirect_to stories_path unless scene

    scene.regenerate_leonardo_generation!(prompt: params[:prompt])
    redirect_to story_path(scene.story_id)
  end

  def regenerate_audio
    scene = find_story_scene
    return redirect_to stories_path unless scene

    scene.regenerate_audio!(text: params[:text])
    redirect_to story_path(scene.story_id)
  end

  private

  # The scene must belong to the story in the URL, and the story to this project.
  def find_story_scene
    story = @project.stories.find_by(id: params[:story_id])
    story&.scenes&.find_by(id: params[:id])
  end
end
