# Draws a cast member's base portrait, then polls until Leonardo finishes.
class GenerateCastPortraitJob < ApplicationJob
  queue_as :default

  def perform(cast_member, generation_id = nil)
    if generation_id
      LeonardoClient.check_cast_portrait(cast_member, generation_id)
    else
      LeonardoClient.generate_cast_portrait(cast_member)
    end
  end
end
