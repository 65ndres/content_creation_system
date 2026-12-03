require "test_helper"

# Buttons that submit somewhere other than their surrounding form need their
# own form: Rails ties each form's CSRF token to that form's URL, so a
# formaction button sending another form's token is rejected.
class ButtonFormsCsrfTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @forgery = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @post = Post.create!(story: @story, caption: "Hello\n#faith")
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @forgery
  end

  test "no page uses formaction buttons" do
    Dir[Rails.root.join("app/views/**/*.erb")].each do |view|
      assert_no_match(/formaction=/, File.read(view), "#{view} uses formaction")
    end
  end

  test "Move back to approvals works from the edit page" do
    @post.approve!(caption: @post.caption, accounts: [ social_accounts(:promesas_instagram) ], at: 1.day.from_now)

    get edit_post_url(@post)
    submit_button_form "unschedule-post-#{@post.id}"

    assert_redirected_to approvals_url
    assert @post.reload.pending?
  end

  test "Decline and Rewrite caption work from Approvals" do
    get approvals_url
    assert_enqueued_with(job: DraftPostCaptionJob) { submit_button_form "redraft-post-#{@post.id}" }
    assert_nil @post.reload.caption

    get approvals_url
    submit_button_form "decline-post-#{@post.id}"
    assert @post.reload.declined?
  end

  test "Retry works from the edit page" do
    @post.approve!(caption: @post.caption, accounts: [ social_accounts(:promesas_instagram) ], at: 1.day.from_now)
    target = @post.post_targets.first
    target.update!(status: "failed", error: "nope")
    @post.refresh_status!

    get edit_post_url(@post)
    assert_enqueued_with(job: PublishTargetJob, args: [ target ]) { submit_button_form "retry-target-#{target.id}" }
    assert target.reload.pending?
  end

  private

  # Post the form the way a browser would: its action, with its own token,
  # after checking a button on the page points at it.
  def submit_button_form(id)
    assert_select "button[form=?]", id
    form = css_select("form##{id}").first
    assert form, "no form ##{id}"
    token = form.at_css("input[name=authenticity_token]")["value"]
    post form["action"], params: { authenticity_token: token }
  end
end
