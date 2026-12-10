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

    def test_pages_of_the_uav_model_match_the_go_reference
      m = load_fixture("uav")
      t = Tree.build(model: m)
      dirs = t.pages.map(&:dir)
      # From tree_test.go's expectations: one folder per documented
      # element and its ancestors, in declaration order.
      assert_includes dirs, "Uav"
      assert_includes dirs, "Uav/UavPart"
      battery = dirs.grep(/\bbattery\z/)
      assert_equal 1, battery.length
      # every page's dir nests under its parent's
      t.pages.each do |n|
        next unless (parent = n.parent)

        assert(n.dir.start_with?("#{parent.dir}/") || parent.dir.empty?,
               "#{n.dir} is not under #{parent.dir}")
      end
    end

    def test_documented_and_empty_pages
      m = load_fixture("uav")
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
  end
end
