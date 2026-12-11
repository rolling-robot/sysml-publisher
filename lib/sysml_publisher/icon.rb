# Copyright 2026 Petr Mukhachev
# SPDX-License-Identifier: MIT

module SysmlPublisher
  # Icon holds an element's sidebar icon, from its Publisher metadata
  # (SB-7):
  #
  #   @Publisher { icon = "settings"; iconColor = "#0f62fe"; }
  #
  # Its attributes are icon, a ligature name of the icon font; iconColor, a
  # CSS colour; and iconFontFamily, the CSS font family to show the name
  # in: Material Icons by default, the other font the site ships with
  # (MaterialSymbolsFont) named to show a Material Symbols glyph, or
  # another font's family, unchecked, which the reader's browser must
  # have.
  module Icon
    PublisherMetadata = "Publisher"

    # FallbackIcon is shown instead of an icon the model asks for but the
    # icon set does not have: the pile of poo, brown on every platform.
    FallbackIcon = "💩"

    # The icon fonts the site ships with (SB-7, SB-8). MaterialIconsFont is
    # the family an icon is shown in unless its Publisher names another; an
    # icon that names MaterialSymbolsFont is shown in Material Symbols, the
    # modern set, whose names are not all Material Icons' (brick, for one).
    MaterialIconsFont = "Material Icons"
    MaterialSymbolsFont = "Material Symbols Outlined"

    # Glyph is what the sidebar shows (a ligature name in an icon font, or
    # FallbackIcon for a name the icon set does not have), in font ("" for
    # the fallback, which no icon font has), in color ("" for the
    # sidebar's).
    Glyph = Data.define(:glyph, :font, :color)

    # The ligature names each shipped icon font has, one per line, so a
    # name the font would draw nothing for is a warning and the fallback
    # instead of a blank space (SB-7, SB-8). material-icons.txt is the
    # font's code point list; material-symbols.txt is the font's own
    # ligature table, since its names exist only there.
    dir = __dir__
    MaterialIconNames = File.readlines(File.join(dir, "material-icons.txt"), chomp: true)
                           .flat_map { |l| l.split }.to_h { |n| [n, true] }.freeze
    MaterialSymbolNames = File.readlines(File.join(dir, "material-symbols.txt"), chomp: true)
                              .flat_map { |l| l.split }.to_h { |n| [n, true] }.freeze

    module_function

    # shipped_icon_names is the ligature names of the icon font font, and
    # whether the site ships that font at all. A family the site does not
    # ship — Font Awesome, say — is the model's own: its names are not
    # checked, and the reader's browser must have it.
    def shipped_icon_names(font)
      case font
      when MaterialIconsFont then [MaterialIconNames, true]
      when MaterialSymbolsFont then [MaterialSymbolNames, true]
      else [nil, false]
      end
    end

    # shipped? reports whether the site ships font: an icon font whose
    # names are checked, and which goes with the site only when a page
    # shows an icon in it (SB-7, SB-8).
    def shipped?(font)
      shipped_icon_names(font)[1]
    end

    # css_font_family? is the grammar of an icon font family: what font
    # names are made of, and nothing that could leave the CSS declaration
    # it is written into (no semicolon, colon, brace, function or
    # backslash).
    def css_font_family?(s)
      s.match?(/\A[A-Za-z0-9 ,'_ -]+\z/)
    end

    # css_color? is the grammar of an icon colour: a hex colour, a colour
    # keyword, or an rgb()/hsl() form, none of which can leave its
    # declaration.
    def css_color?(s)
      return false unless s.match?(/\A(#[0-9A-Fa-f]+|[A-Za-z]+|(?:rgb|rgba|hsl|hsla)\([0-9A-Za-z.,% -]+\))\z/)

      return [3, 4, 6, 8].include?(s.length - 1) if s.start_with?("#")

      true
    end
  end
end
