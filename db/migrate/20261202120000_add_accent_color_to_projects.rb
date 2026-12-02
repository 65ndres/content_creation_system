# A signature color per project: the dot in the switcher and the line along
# the top of its pages. Gold stays the studio's own accent.
class AddAccentColorToProjects < ActiveRecord::Migration[8.1]
  def up
    add_column :projects, :accent_color, :string
    execute "UPDATE projects SET accent_color = '#c9a24a' WHERE slug = 'promesas'"
    execute "UPDATE projects SET accent_color = '#b8a6e8' WHERE slug = 'tiny-rest'"
  end

  def down
    remove_column :projects, :accent_color
  end
end
