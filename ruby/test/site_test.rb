# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The site (stage 4): the rendered pages' HTML, the warnings as lines,
# and the marked-folder write rule (CLI-4).
require_relative "test_helper"

module SysmlPublisher
  class SiteTest < Minitest::Test
    MODEL = <<~'SYSML'
      package S {
        part def Wheel {
          doc /* = Wheel
          A wheel.
          */
          rep language "adoc" /* = Wheel page
          Wheels roll.
          */
        }
        part def Bike {
          doc /* = Bike
          Two {sysml-name:Wheel}s.
          */
          rep language "adoc" /* = Bike page

          sysml-doc::[]

          sysml-member-list::[]
          */
          part front : Wheel {
            doc /* The front wheel. */
          }
        }
      }
    SYSML

    def setup
      @dir = Dir.mktmpdir("site-test")
      File.write(File.join(@dir, "s.sysml"), MODEL)
      @out = File.join(@dir, "out")
    end

    def teardown
      FileUtils.remove_entry(@dir)
    end

    def publish(argv = [])
      quiet_cli(["-api", Servicetest.api, "-model", @dir, "-out", @out] + argv)
    end

    def test_the_site_is_a_page_tree_with_assets_and_marker
      assert_equal CLI::ExitOK, publish
      files = Dir.glob(File.join(@out, "**", "*"), File::FNM_DOTMATCH)
                 .select { |p| File.file?(p) }.map { |p| p.delete_prefix("#{@out}/") }
      assert_includes files, "index.html"
      assert_includes files, "S/Bike/index.html"
      assert_includes files, "S/Bike/front/index.html"
      assert_includes files, "assets/layout.css"
      assert_includes files, "assets/sort.js"
      assert_includes files, ".sysml-publish"
    end

    def test_the_page_shows_the_title_the_doc_and_the_member_list
      publish
      bike = File.read(File.join(@out, "S", "Bike", "index.html"))
      assert_includes bike, "<h1>Bike page</h1>"
      assert_includes bike, "Two"
      assert_includes bike, %(<a href="front/index.html">front</a> (Wheel))
      assert_includes bike, "qualified-name"
      # the sidebar links the other pages
      assert_includes bike, %(href="../Wheel/index.html")
    end

    def test_empty_ancestor_pages_say_so
      publish
      pkg = File.read(File.join(@out, "S", "index.html"))
      assert_includes pkg, "empty-page"
      assert_includes pkg, "<h1>S</h1>"
    end

    def test_writing_refuses_an_unmarked_folder
      FileUtils.mkdir_p(@out)
      File.write(File.join(@out, "keep.txt"), "user content")
      code, log = cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out])
      assert_equal CLI::ExitFailure, code
      assert_match(/refusing to replace a folder/, log)
      assert File.file?(File.join(@out, "keep.txt"))
    end

    def test_writing_replaces_a_marked_folder
      publish
      # A stale file the previous run wrote goes away on the next run.
      File.write(File.join(@out, "stale.txt"), "x")
      File.write(File.join(@out, "S", "Bike", "stale.html"), "x")
      assert_equal CLI::ExitOK, publish
      refute File.exist?(File.join(@out, "stale.txt"))
      refute File.exist?(File.join(@out, "S", "Bike", "stale.html"))
      assert File.file?(File.join(@out, "S", "Bike", "index.html"))
    end

    def test_a_model_with_errors_writes_nothing
      File.write(File.join(@dir, "bad.sysml"), "package B { part = }")
      code, log = cli_log(["-api", Servicetest.api, "-model", @dir, "-out", @out])
      assert_equal CLI::ExitFailure, code
      assert_match(/model error/, log)
      assert_match(/nothing written/, log)
      refute File.exist?(File.join(@out, "index.html"))
      File.delete(File.join(@dir, "bad.sysml"))
    end
  end
end
