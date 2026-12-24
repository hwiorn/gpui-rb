# frozen_string_literal: true

unless ENV["GPUI_GUI_TESTS"] == "1"
  warn "Skipped: visible window tests require GPUI_GUI_TESTS=1"
  exit 0
end

require "tmpdir"
require "open3"
require "gpui"

abort "macOS only" unless RUBY_PLATFORM.include?("darwin")

if ARGV.first
  require ARGV.fetch(0)
  clicked = 0
  scenario = ENV.fetch("SCENARIO")
  text = GPUI.state("")
  reads = 0
  table = GPUI::TableModel.new(["Row"], count: 100_000) { |i| reads += 1; [i.to_s] }
  begin
    GPUI.run(title: "Lifecycle") do |ui|
      next ui.input(text) if scenario == "input"
      next ui.virtual_table(table, height: 240) if scenario == "table"
      ui.button("Test", appearance: ->(face) { face.text("Test") }) do
        clicked += 1
        raise ArgumentError, "from button" if ENV.fetch("SCENARIO") == "error"
      end
    end
  rescue ArgumentError => e
    raise unless ENV.fetch("SCENARIO") == "error" && e.message == "from button"
    puts "raised:#{clicked}"
  else
    if scenario == "input"
      puts "input:#{text.value}"
    elsif scenario == "table"
      raise "unexpected reads: #{reads}" unless reads.between?(1, 512)
      puts "reads:#{reads}", "table:ok"
    else
      puts "returned:#{clicked}"
    end
  end
  exit
end

# Drive only the current process's window, without accessibility permissions.
Dir.mktmpdir do |dir|
  helper = File.join(dir, "fixture.bundle")
  source = File.join(dir, "fixture.m")
  File.write(source, <<~OBJC)
    #import <Cocoa/Cocoa.h>
    static void drive(void) {
        NSWindow *window = nil;
        for (NSWindow *candidate in NSApp.windows) {
          if ([candidate.title isEqualToString:@"Lifecycle"]) { window = candidate; break; }
        }
        if (!window || !window.isVisible) {
          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{ drive(); });
          return;
        }
        if ([NSProcessInfo.processInfo.environment[@"SCENARIO"] isEqualToString:@"keyboard"]) {
          for (NSString *key in @[@"\\t", @"\\r"]) {
            for (int phase = NSEventTypeKeyDown; phase <= NSEventTypeKeyUp; phase++)
            [window sendEvent:[NSEvent keyEventWithType:phase location:NSZeroPoint modifierFlags:0
              timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil
              characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:[key isEqualToString:@"\\t"] ? 48 : 36]];
          }
        } else {
        NSPoint point = NSMakePoint(12, window.contentView.bounds.size.height - 12);
        for (int type = NSEventTypeLeftMouseDown; type <= NSEventTypeLeftMouseUp; type++) {
          [window sendEvent:[NSEvent mouseEventWithType:type location:point modifierFlags:0
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
            context:nil eventNumber:0 clickCount:1 pressure:1]];
        }
        }
        if ([NSProcessInfo.processInfo.environment[@"SCENARIO"] isEqualToString:@"input"]) {
          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 8), dispatch_get_main_queue(), ^{
            [(id<NSTextInputClient>)window.firstResponder insertText:@"한글" replacementRange:NSMakeRange(NSNotFound, 0)];
          });
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
          [window performClose:nil];
        });
    }
    void Init_fixture(void) {
      alarm(12);
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ drive(); });
    }
  OBJC
  system("clang", "-bundle", "-framework", "Cocoa", "-o", helper, source, exception: true)
  { "close" => "returned:1", "error" => "raised:1", "keyboard" => "returned:1", "table" => "table:ok", "input" => "input:한글" }.each do |scenario, expected|
    output, status = Open3.capture2e({ "SCENARIO" => scenario }, RbConfig.ruby, __FILE__, helper)
    abort "#{scenario} #{status}: #{output.lines.first(10).join}" unless status.success? && output.lines.map(&:strip).include?(expected)
    puts "#{scenario}: #{expected}"
  end
end
