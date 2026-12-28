# The project's shared recurring characters (CastMember), one art style at a
# time: their fixed descriptions and base portraits.
class CastMembersController < ActionController::Base
  include ProjectScoped

  layout "dashboard"

  def index
    load_cast
    @cast_member = @project.cast_members.new(style: @style)
  end

  def create
    @cast_member = @project.cast_members.new(cast_member_params)
    if @cast_member.save
      @cast_member.generate_portrait!
      redirect_to cast_members_path(style: @cast_member.style), notice: "Added #{@cast_member.name}. Drawing the portrait…"
    else
      @style = @cast_member.style.presence || default_style
      load_cast
      render :index, status: :unprocessable_entity
    end
  end

  def update
    member = @project.cast_members.find(params[:id])
    look_changed = member.look != cast_member_params[:look].to_s.strip
    if member.update(cast_member_params.except(:style))
      member.generate_portrait! if look_changed
      notice = look_changed ? "Saved #{member.name}. Redrawing the portrait from the new description…" : "Saved #{member.name}."
      redirect_to cast_members_path(style: member.style, anchor: "cast-#{member.id}"), notice: notice
    else
      redirect_to cast_members_path(style: member.style), alert: member.errors.full_messages.to_sentence
    end
  end

  def portrait
    member = @project.cast_members.find(params[:id])
    member.generate_portrait!
    redirect_to cast_members_path(style: member.style, anchor: "cast-#{member.id}"), notice: "Redrawing #{member.name}'s portrait…"
  end

  private

  def load_cast
    @styles = (@project.cast_members.distinct.pluck(:style) + @project.story_types.where.not(cast_style: nil).distinct.pluck(:cast_style)).uniq.sort
    @style ||= params[:style].presence_in(@styles) || default_style
    @cast = @project.cast_members.styled(@style)
    @story_types = @project.story_types.where(cast_style: @style).order(:name)
  end

  def default_style
    @styles&.first || "anime"
  end

  def cast_member_params
    params.fetch(:cast_member, {}).permit(:style, :name, :aliases, :look)
  end
end
