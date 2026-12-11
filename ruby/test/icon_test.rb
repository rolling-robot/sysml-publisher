# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

# Sidebar icons (SB-7, SB-8): the @Publisher annotation's icon, colour
# and font family, inherited over the element's generals breadth first,
# each unusable value a warning and a fallback, never an error.
require_relative "test_helper"

module SysmlPublisher
  class IconTest < Minitest::Test
    def load_fixture(name)
      dir = File.join(FIXTURES, name)
      skip("the fixture #{name} is not there") unless Dir.exist?(dir)
      m = ModelFolder.new(dir:, api: Servicetest.api).load
      Minitest.after_run { m.close } rescue m.close
      m
    end

    def page(t, dir)
      n = t.pages.find { |p| p.dir == dir }
      flunk("no page at #{dir}; pages: #{t.pages.map(&:dir).inspect}") unless n
      n
    end

    def glyph(glyph, font = Icon::MaterialIconsFont, color = "")
      Icon::Glyph.new(glyph:, font:, color:)
    end

    # SB-7, SB-8: each page's icon is its own Publisher's, or the nearest
    # over its generals breadth first; a name the icon set does not
    # have, a non-string value, a colour that is no CSS colour and a
    # family that is no font family name warn and fall back; an
    # annotation that binds no icon is passed over; a page with no
    # Publisher, and one typed only by the standard library, has none.
    def test_the_icons
      m = load_fixture("icons")
      t = Tree.build(model: m)
      cases = [
        # the element's own annotation
        ["Icons/Wheel", glyph("settings", Icon::MaterialIconsFont, "#0f62fe")],
        ["Icons/spare", glyph("home")],
        # inherited over the type
        ["Icons/front", glyph("settings", Icon::MaterialIconsFont, "#0f62fe")],
        # the nearest annotation wins over a farther one
        ["Icons/Sport", glyph("sports_motorsports")],
        ["Icons/rear", glyph("sports_motorsports")],
        # an annotation that binds no icon is passed over, its colour too
        ["Icons/colored", glyph("settings", Icon::MaterialIconsFont, "#0f62fe")],
        ["Icons/prefixed", glyph("settings", Icon::MaterialIconsFont, "#0f62fe")],
        # a name the icon set has not: the fallback glyph, no icon font
        ["Icons/broken", glyph(Icon::FallbackIcon, "")],
        ["Icons/bad2", glyph(Icon::FallbackIcon, "")],
        # another icon font: the name is the font's own, unchecked
        ["Icons/custom", glyph("fa-house", "Font Awesome 6 Free")],
        # a colour that is no CSS colour: the icon stays, the colour does not
        ["Icons/badcolor", glyph("folder")],
        # a value that is no string literal: the fallback glyph
        ["Icons/notstring", glyph(Icon::FallbackIcon, "")],
        # an icon is not only for parts
        ["Icons/Tools", glyph("construction")],
        # a Material Symbols name, in the family the site ships for it (SB-8)
        ["Icons/Building", glyph("brick", Icon::MaterialSymbolsFont, "#0f62fe")],
        # the same name in the default font: Material Icons has no brick
        ["Icons/BrickDefault", glyph(Icon::FallbackIcon, "")],
        # a name neither shipped font has
        ["Icons/SymbolsBad", glyph(Icon::FallbackIcon, "")],
        # a page without a Publisher: no icon
        ["Icons", nil],
        # a page typed by a standard-library element: no icon, and the
        # walk does not read the library
        ["Icons/gadget", nil]
      ]
      cases.each do |(dir, want)|
        got = page(t, dir).icon
        if want.nil?
          assert_nil got, dir
        else
          assert_equal want, got, dir
        end
      end
    end

    # SB-7, SB-8: each unusable icon value warns, naming the element that
    # carries the annotation, once however many pages show it.
    def test_the_icon_warnings
      m = load_fixture("icons")
      t = Tree.build(model: m)
      want = [
        %(Icons::broken: icon "sprocket" is not a Material Icons name; showing #{Icon::FallbackIcon}),
        %(Icons::badcolor: iconColor "not a colour" is not a CSS colour; using the sidebar's),
        %(Icons::notstring: icon is not a string literal; showing #{Icon::FallbackIcon}),
        %(Icons::Bad: icon "nope" is not a Material Icons name; showing #{Icon::FallbackIcon}),
        %(Icons::BrickDefault: icon "brick" is not a Material Icons name; showing #{Icon::FallbackIcon}),
        %(Icons::SymbolsBad: icon "sprocket" is not a Material Symbols Outlined name; showing #{Icon::FallbackIcon})
      ]
      assert_equal want, t.warnings
    end

    # SB-7: the Adoc library's skeletons each carry a Publisher, so every
    # #adoc element — and every element typed by a skeleton — shows its
    # kind's icon: one annotation per kind in the library serves the
    # whole model, however far it is.
    def test_icons_from_the_adoc_library
      m = load_fixture("adoc")
      t = Tree.build(model: m)
      cases = [
        # #adoc part p, annotated through the keyword
        ["Model/p", glyph("brick", Icon::MaterialSymbolsFont)],
        # part unannotated : AdocPart, annotated through its typing
        ["Model/unannotated", glyph("brick", Icon::MaterialSymbolsFont)],
        ["Model/a", glyph("label_important")],
        ["Model/r", glyph("checklist")],
        ["Model/sys/i", glyph("settings_ethernet")]
      ]
      cases.each do |(dir, want)|
        assert_equal want, page(t, dir).icon, dir
      end
      # a page that no skeleton gives content to: no icon from the library
      assert_nil page(t, "Model/sys").icon
    end

    # SB-7, SB-8: the names each shipped font has come from the font
    # itself, so a name that passes is a name the font draws; a family
    # the site does not ship is unchecked.
    def test_the_icon_name_lists
      cases = [
        [Icon::MaterialIconsFont, "settings", true],
        [Icon::MaterialIconsFont, "brick", false],
        [Icon::MaterialSymbolsFont, "settings", true],
        [Icon::MaterialSymbolsFont, "brick", true],
        [Icon::MaterialSymbolsFont, "sprocket", false]
      ]
      cases.each do |(font, name, has)|
        names, shipped = Icon.shipped_icon_names(font)
        assert shipped, font
        assert_equal has, !!names[name], "#{font} #{name}"
      end
      ["", "Font Awesome 6 Free"].each do |font|
        refute Icon.shipped?(font), font
        names, shipped = Icon.shipped_icon_names(font)
        assert_nil names, font
        refute shipped, font
      end
    end

    # SB-7, SB-8: the colour and font family an icon is written with are
    # checked — what CSS colour and font-family names are made of
    # passes, anything that could leave the CSS declaration does not.
    def test_the_icon_css_values
      colours = [
        ["#0f62fe", true], ["#fff", true], ["#abcd", true], ["#aabbccdd", true],
        ["rebeccapurple", true], ["currentColor", true],
        ["rgb(15, 98, 254)", true], ["hsl(210, 100%, 50%)", true],
        ["", false], ["#", false], ["#12345", false], ["#1234567", false],
        ["red; background: url(x)", false], ["rgb(1;2)", false],
        ["var(--colour)", false], ["url(x)", false]
      ]
      colours.each do |(value, ok)|
        assert_equal ok, Icon.css_color?(value), "colour #{value.inspect}"
      end
      fonts = [
        ["Material Icons", true], ["Font Awesome 6 Free", true],
        ["'Noto Emoji'", true], ["Segoe UI, sans-serif", true],
        ["", false], ['"Material Icons"', false],
        ["Material Icons; color: red", false], ["url(x)", false],
        ["Font\\Awesome", false]
      ]
      fonts.each do |(value, ok)|
        assert_equal ok, Icon.css_font_family?(value), "font #{value.inspect}"
      end
    end
  end
end
