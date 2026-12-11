# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# The page tree (stage 3): which pages exist, where they are written, and
# what each shows. The fixtures document their expected output in //
# notes.
require_relative "test_helper"

module SysmlPublisher
  class TreeTest < Minitest::Test
    def load_fixture(name)
      dir = File.join(FIXTURES, name)
      skip("the fixture #{name} is not there") unless Dir.exist?(dir)
      m = ModelFolder.new(dir:, api: Servicetest.api).load
      Minitest.after_run { m.close } rescue m.close
      m
    end

    # load_uav loads the user's multi-file UAV model (model/ in the repo
    # root), which the Go suite's smoke tests also run; no testdata copy.
    def load_uav
      dir = File.expand_path("../../model", __dir__)
      m = ModelFolder.new(dir:, api: Servicetest.api).load
      Minitest.after_run { m.close } rescue m.close
      m
    end

    # PG-1, PT-1: the multi-file UAV model's pages, through the real
    # stack; the nested dirs follow the containment tree.
    def test_pages_of_the_uav_model_match_the_go_reference
      m = load_uav
      t = Tree.build(model: m)
      dirs = t.pages.map(&:dir)
      # One folder per documented element and its ancestors, in
      # declaration order: the definitions package, the #adoc library's
      # pages, the payloads, the system's parts and links, the kinds.
      assert_includes dirs, "UavDefinitions/UavPart"
      assert_includes dirs, "System/uavSystem/uav/wing"
      battery = dirs.grep(/\bbattery\z/)
      assert_equal 1, battery.length
      assert_equal "System/uavSystem/uav/battery", battery[0]
      # every page's dir nests under its parent's
      t.pages.each do |n|
        next unless (parent = n.parent)

        assert(n.dir.start_with?("#{parent.dir}/") || parent.dir.empty?,
               "#{n.dir} is not under #{parent.dir}")
      end
    end

    def test_documented_and_empty_pages
      m = load_uav
      t = Tree.build(model: m)
      documented = t.pages.select(&:documented?)
      assert documented.length.positive?, "the fixture documents elements"
      assert documented.length < t.pages.length, "ancestors without reps are empty pages"
    end

    def test_segment_makes_names_filesystem_safe
      assert_equal "a_b", Tree::Builder.segment("a/b")
      assert_equal "a_b", Tree::Builder.segment("a\\b")
      assert_equal "a_b", Tree::Builder.segment("a:b")
      assert_equal "_.x", Tree::Builder.segment(".x") # a leading dot gets an underscore before it
      assert_equal "_", Tree::Builder.segment(" ")
    end

    def test_unique_suffixed_clashes_case_insensitively
      used = {}
      assert_equal "Wheel", Tree::Builder.unique("Wheel", used)
      assert_equal "wheel-2", Tree::Builder.unique("wheel", used)
      assert_equal "Wheel-3", Tree::Builder.unique("Wheel", used)
    end

    def test_href_is_the_shortest_relative_path
      root = Tree::Node.new(dir: "")
      a = Tree::Node.new(dir: "A")
      b = Tree::Node.new(dir: "A/B")
      c = Tree::Node.new(dir: "C")
      assert_equal "index.html", Tree::Tree.href(root, root)
      assert_equal "A/index.html", Tree::Tree.href(root, a)
      assert_equal "../index.html", Tree::Tree.href(a, root)
      assert_equal "B/index.html", Tree::Tree.href(a, b)
      assert_equal "../A/B/index.html", Tree::Tree.href(c, b)
      assert_equal "../../C/index.html", Tree::Tree.href(b, c)
    end

    def test_href_escapes_segments_and_plus
      a = Tree::Node.new(dir: "top speed")
      b = Tree::Node.new(dir: "c++")
      assert_equal "../c%2B%2B/index.html", Tree::Tree.href(a, b)
      assert_equal "../top%20speed/index.html", Tree::Tree.href(b, a)
    end

    # PG-4: a representation in another language is ignored with a
    # warning naming the element and the language; the rest of the model
    # is paged as usual.
    def test_other_languages_are_skipped
      m = load_fixture("otherlang")
      t = Tree.build(model: m)
      assert_equal %w[Other Other/up], t.pages.map(&:dir)
      assert_equal 1, t.warnings.length
      assert_includes t.warnings[0], "Other::md"
      assert_includes t.warnings[0], '"markdown"'
    end

    # PG-5, PT-6: an element without a name is Unnamed wherever its name
    # is shown, its page folder is unnamed-N numbered among the unnamed
    # siblings, and the tree warns once for each unnamed page.
    def test_unnamed_elements
      m = load_fixture("unnamed")
      t = Tree.build(model: m)
      assert_equal %w[U U/pd U/unnamed-1 U/unnamed-2], t.pages.map(&:dir)
      %w[U/unnamed-1 U/unnamed-2].each do |d|
        n = t.pages.find { |p| p.dir == d }
        assert_equal Tree::UnnamedName, n.name, d
        assert n.unnamed, d
      end
      assert_equal 2, t.warnings.length
      t.warnings.each { |w| assert_includes w, "element has no name" }
    end

    # PG-5: an unnamed element's page carries its positional name
    # (Model::@N), which messages and the page show.
    def test_unnamed_node
      m = load_fixture("unnamed")
      t = Tree.build(model: m)
      n = t.pages.find { |p| p.dir == "U/unnamed-1" }
      assert_match(/\AU::@\d+\z/, n.qualified_name)
    end

    # DS-2: every file of the model folder goes to the service as one
    # model, so references across files resolve — the top file's usage
    # inherits the library file's representation.
    def test_cross_file_references_resolve
      m = load_fixture("crossfile")
      t = Tree.build(model: m)
      assert_equal %w[Lib Lib/pd Top Top/x], t.pages.map(&:dir)
      x = t.pages.find { |p| p.dir == "Top/x" }
      bodies = x.inherited.map { |r| "#{t.by_id[r.owner]&.name}: #{r.body.strip}" }
      assert_equal ["pd: From lib"], bodies
    end

    # DS-2: hidden files and folders (names starting with a dot) are not
    # the model — editor lock files and .git are skipped.
    def test_hidden_files_are_ignored
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "m.sysml"), "package P {\n}\n")
        File.write(File.join(dir, ".lock.sysml"), "package Lock {\n}\n")
        Dir.mkdir(File.join(dir, ".git"))
        File.write(File.join(dir, ".git", "h.sysml"), "package H {\n}\n")
        Dir.mkdir(File.join(dir, "sub"))
        File.write(File.join(dir, "sub", "s.sysml"), "package S {\n}\n")
        files = ModelFolder.model_files(dir).map { |f| f.delete_prefix("#{dir}/") }
        assert_equal ["m.sysml", "sub/s.sysml"], files
      end
    end
  end
end
