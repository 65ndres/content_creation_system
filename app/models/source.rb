class Source < ApplicationRecord
  belongs_to :project
  has_many :stories, dependent: :restrict_with_error

  def dashboard_label
    snippet = text.to_s.gsub(/\s+/, " ").strip.truncate(72)
    "##{id} · #{snippet.presence || "empty"}"
  end
end
