require "gpui"

GPUI.run do |ui|
  ui.center do |center|
    center.scroll(height: 180) do |scroll|
      scroll.grid(columns: 3, gap: 6) do |grid|
        90.times { |i| grid.text(i.to_s) }
      end
    end
  end
end
