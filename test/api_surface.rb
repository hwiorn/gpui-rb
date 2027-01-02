# frozen_string_literal: true

require "gpui/testing"
require "rbs"

# Locate the signatures beside the actual loaded Ruby (checkout or installed
# gem). A static completion list alone cannot notice new, untyped helpers.
root = File.expand_path("../..", GPUI.method(:build).source_location.first)
api = Hash.new { |classes, key| classes[key] = {} }
collect = lambda do |declaration, prefix|
  next unless declaration.respond_to?(:members)

  scope = prefix + declaration.name.to_s
  declaration.members.each do |member|
    case member
    when RBS::AST::Members::MethodDefinition
      key = member.kind == :singleton ? scope + "." : scope
      api[key][member.name] = member
    when RBS::AST::Members::Alias
      key = member.singleton? ? scope + "." : scope
      api[key][member.new_name] = api[key].fetch(member.old_name)
    when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
      collect.call(member, scope + "::")
    end
  end
end
Dir[File.join(root, "sig", "**", "*.rbs")].each do |file|
  _, _, declarations = RBS::Parser.parse_signature(File.read(file))
  declarations.each { |declaration| collect.call(declaration, "") }
end

surfaces = {
  "GPUI." => GPUI.singleton_methods(false),
  "GPUI::Builder" => GPUI::Builder.public_instance_methods(false) - [:children],
  "GPUI::Desktop" => GPUI::Desktop.public_instance_methods(false) -
    %i[drain pending? closed? notification_response stop reply notice focus_request drop_focus_request web_views],
  "GPUI::Tasks" => %i[async after every animate],
  "GPUI::PixelBuffer" => %i[initialize with_native],
  "GPUI::NativePixelBuffer" => [:closed?],
  "GPUI::MotionChild" => %i[content mount],
  "GPUI::PixelBuffer." => %i[from_planes validate_size],
  "GPUI::Viewport" => [:initialize],
  "GPUI::Form" => %i[initialize [] values errors dirty? valid? load reset submit],
  "GPUI::Field" => %i[initialize required validate error valid? validation_error reveal restore],
  "GPUI::History" => %i[initialize value revision dirty? save reset commit undo? redo? undo redo],
  "GPUI::JsonStore" => %i[initialize read write],
  "GPUI::Calendar" => %i[initialize value month select move render],
  "GPUI::ChartViewport" => %i[initialize range live? pan zoom seek live!],
  "GPUI::DataGrid" => %i[initialize query order count total selected selected_key select replace update apply revision search sort_by reset render],
  "GPUI::Navigation" => %i[initialize current revision back? forward? push back forward reset],
  "GPUI::Document." => [:import],
  "GPUI::Document" => %i[initialize dirty? line_count undo? redo? undo redo save find find_next find_previous go_to selection search_revision replace replace_all byte_selection export_copy],
  "GPUI::GalleryCache" => %i[initialize fetch size clear],
  "GPUI::SpriteAsset" => [:initialize],
  "GPUI::Accessibility." => %i[node switch spin_button],
  "GPUI::ImageProvider" => %i[initialize resolve load remove generation invalidate],
  "GPUI::ImageRegistry" => %i[initialize register extensions loader_for],
  "GPUI::ImageStyle." => [:new],
  "GPUI::Image" => [:image_style],
  "GPUI::ImageBytes" => [:image_style],
  "GPUI::ImageAsset." => [:new],
  "GPUI::ImageAsset" => [:key],
  "GPUI::CachePixels." => [:new],
  "GPUI::ScopeAction." => [:new],
  "GPUI::ScopeAction" => [:to_h],
  "GPUI::EventScope." => [:debug_selectors?],
  "GPUI::DragChannel" => %i[initialize accepts?],
  "GPUI::ListFocusHandle" => %i[index focused? focus],
  "GPUI::UniformListSnapshot" => %i[row_y logical_scroll_top_index],
  "GPUI::ElementFrame" => [:source_location],
  "GPUI::MotionFrame" => %i[text canvas button content row column],
  "GPUI::TextMetrics" => %i[line_layouts line_layout_for_index position_for_index index_for_position],
  "GPUI::Image." => %i[extensions extensions_for],
  "GPUI::ImageStore" => %i[initialize load snapshot [] length empty? clear remove remove_asset],
  "GPUI::ImageCacheItem" => %i[get use_image],
  "GPUI::Animation." => [:sample],
  "GPUI::Animation" => %i[initialize repeat repeat_synced with_easing with_max_fps with_steps to_h],
  "GPUI::Tooltip" => [:initialize],
  "GPUI::RoutedEvent" => %i[stop_propagation prevent_default],
  "GPUI::Interactivity" => %i[initialize source_location request_layout prepaint paint],
  "GPUI::DragMoveEvent" => %i[dragged_item inside?],
  "GPUI::ScrollHandle" => [:initialize, *GPUI::ScrollHandle.public_instance_methods(false)],
  "GPUI::ScrollAnchor." => [:for_handle],
  "GPUI::ScrollAnchor" => [:scroll_to],
  "GPUI::ListState" => [:initialize, *GPUI::ListState.public_instance_methods(false) - %i[alignment overdraw]],
  "GPUI::UniformListScrollHandle" => [:initialize, *GPUI::UniformListScrollHandle.public_instance_methods(false)],
  "GPUI::UniformListDecoration" => %i[initialize compute],
  "GPUI::UniformListDecoration." => %i[overlay interactive],
  "GPUI::DragPayload." => [:new],
  "GPUI::DragPreview" => [:initialize],
  "GPUI::WindowFeatures" => %i[initialize to_h],
  "GPUI::WindowFeatures." => %i[encode native_views? layer_shell?],
  "GPUI::WebView" => [:initialize, *GPUI::WebView.public_instance_methods(false) - %i[id inspect]],
  "GPUI::WebCookie." => [:new],
  "GPUI::WebCookie" => [:sent_to?],
  "GPUI::Testing::Driver." => %i[load load_windows],
  "GPUI::Testing::Driver" => [:initialize, *GPUI::Testing::Driver.public_instance_methods(false)],
  "GPUI::Picker" => [:initialize],
  "GPUI::Windows" => [:window],
  "GPUI::Drawing" => %i[rect circle line text polyline polygon gradient gradient_polygon pattern shadow path gradient_path],
  "GPUI::Path" => [:initialize],
  "GPUI::Path::Builder" => %i[move_to line_to curve_to cubic_bezier_to arc_to close],
  "GPUI::Style." => [:new],
  "GPUI::Gradient." => [:new],
  "GPUI::Pattern." => [:new],
  "GPUI::Checkerboard." => [:new],
  "GPUI::Shadow." => [:new],
  "GPUI::LinkText" => %i[span link],
  "GPUI::Inline" => %i[span run highlight font_family]
}
surfaces.each do |scope, methods|
  klass = Object.const_get(scope.delete_suffix("."))
  methods.each do |name|
    implementation = scope.end_with?(".") ? klass.method(name) : klass.instance_method(name)
    signature = api[scope].fetch(name) { abort "Missing RBS: #{scope} #{name}" }
    keywords = signature.overloads.flat_map do |overload|
      type = overload.method_type.type
      type.required_keywords.keys + type.optional_keywords.keys
    end
    explicit = implementation.parameters.filter_map { |kind, key| key if %i[key keyreq].include?(kind) }
    missing = explicit - keywords
    abort "Missing keywords in RBS: #{scope} #{name}: #{missing.join(', ')}" unless missing.empty?
  end
end
puts "Audited #{surfaces.values.sum(&:size)} Ruby API methods against packaged RBS"
