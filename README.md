# sysml-publish

`sysml-publish` turns a SysML v2 textual model into a static HTML website. You
write the documentation inside the model, as AsciiDoc textual representations
(`rep language "asciidoc"`), and the tool gives every documented element a page,
arranged as the model's containment tree, with that tree as a navigation
sidebar on every page. Small `sysml-*` macros pull live data from the model into
the text: names, `doc` comments, member lists, metadata tables, evaluated
attribute values with their units, and the relationships of a requirement.

The tool does not parse the model itself and does not hold one in memory: it
sends the files' text to a [sysml-grpc](https://github.com/Open-MBEE/OpenSysML)
service, which parses the model, holds it, and answers the tool's reads over
the SysML v2 API surface it serves. The AsciiDoc is rendered by the original
[Ruby Asciidoctor](https://asciidoctor.org), which the tool embeds as a gem:
you need a Ruby installation to run it (see
[Requirements and building](#requirements-and-building)). The output is plain
HTML and CSS that opens straight from disk.

## Quick start

Install the tool (see [Requirements and building](#requirements-and-building)):

```sh
git clone https://github.com/rolling-robot/sysml-publisher.git
cd sysml-publisher && bundle install
```

Run it with `-api local` and the tool brings up its own sysml-grpc for the
run — found on your `PATH`, or built from the OpenSysML repository — and
stops it after:

```sh
bin/sysml-publish -api local
```

Or start a service yourself, from the OpenSysML repository, and name it:

```sh
git clone https://github.com/Open-MBEE/OpenSysML && cd OpenSysML
go run ./cmd/sysml-grpc        # serves localhost:50051 until you stop it

sysml-publish -api localhost:50051
```

Put a model in `./model`. The example in this repository is a fixed-wing UAV
model in five files plus `libraries/Adoc.sysml`, the `#adoc` documentation
library (see below). The snippets below are
shortened: the full files are in [`model/`](model/).

`model/definitions.sysml` holds the shared part template and the component
parts. None of them writes page text of its own: each is annotated `#adoc`, so
its page is the library's `AdocPart` skeleton — the element's name and doc, a
table of its attributes and values, its members and its interfaces. The parts
are `abstract` usages, and a concrete part subsets the one it refines;
subsetting carries the attributes, ports and skeleton along:

```sysml
package UavDefinitions {
    private import ScalarValues::*;
    private import SI::*;
    private import Adoc::*;

    abstract #adoc part <up> UavPart : Adoc::AdocPart {
        attribute mass : ISQ::MassValue default 0.1 [kg];
        attribute power : ISQ::PowerValue default 0 [W];
    }

    abstract #adoc part Battery :> UavPart {
        doc /*
        The flight battery stores the energy for the electric motor and the
        avionics.
        */
        attribute :>> mass = 8 [kg];
        attribute capacity : ISQ::ElectricChargeValue default 22 [A*h];
        attribute voltage : ISQ::ElectricPotentialValue default 50.4 [V];
        port powerOut : UavLinks::PowerPort;
    }
}
```

`UavPart` names `AdocPart` explicitly because this OpenSysML build does not
export the annotation's implied specialization for a definition or a typed
usage (AGENTS.md §13, 20); the `#adoc` keyword still marks every part.

`model/uavkinds.sysml` defines the general air vehicle the system specialises:

```sysml
package UavKinds {
    private import ScalarValues::*;
    private import SI::*;
    private import UavDefinitions::*;
    private import Adoc::*;

    #adoc part <U> uav :> UavDefinitions::UavPart {
        attribute :>> mass = 50 [kg];
        attribute cruiseSpeed : ISQ::SpeedValue default 25 [m/s];
        attribute endurance : ISQ::DurationValue default 90 [min];
        attribute range : ISQ::LengthValue = endurance * cruiseSpeed;
        attribute emptyMass : ISQ::MassValue default 42 [kg];
        attribute payloadCapacity : ISQ::MassValue default 8 [kg];
    }
}
```

`model/system.sysml` puts the UAV and its ground remote control in one part,
so the links have a common owner and the system view can draw them:

```sysml
package System {
    private import ScalarValues::*;
    private import SI::*;
    private import UavDefinitions::*;
    private import Views::*;
    private import StandardViewDefinitions::*;
    private import Adoc::*;

    #adoc part <us> uavSystem {
        #adoc part <U1> uav :> UavKinds::uav {
            // fuselage, wing, tail, landing gear, motor, propeller,
            // flightController, imu, gps, payloadBay ...
            #adoc part battery :> Battery { port :>> powerOut : UavLinks::PowerPort; }
            #adoc part powerDistribution :> PowerDistribution {
                port :>> battery : UavLinks::PowerPort;
                port :>> bec : UavLinks::PowerPort;
                port :>> motorController : UavLinks::PowerPort;
            }
            #adoc part bec :> Bec {
                port :>> powerIn : UavLinks::PowerPort;
                port :>> flightController : UavLinks::PowerPort;
            }
            #adoc part motorController :> MotorController {
                port :>> powerIn : UavLinks::PowerPort;
                port :>> motor : UavLinks::PowerPort;
            }
            #adoc part payloadRadio :> Payloads::PayloadRadio {
                port :>> rf : UavLinks::RfPort;
                port :>> data : Payloads::DataPort;
            }
            #adoc part commandAntenna :> Antenna { port :>> rf : UavLinks::RfPort; }
            #adoc part dataAntenna :> Antenna { port :>> rf : UavLinks::RfPort; }

            #adoc interface batteryPower connect (battery.powerOut, powerDistribution.battery);
            #adoc interface becPower connect (powerDistribution.bec, bec.powerIn);
            #adoc interface motorControllerPower connect (powerDistribution.motorController, motorController.powerIn);
            #adoc interface motorPower connect (motorController.motor, motor.powerIn);
            #adoc interface payloadRfLink connect (payloadRadio.rf, dataAntenna.rf);
        }
        #adoc part <RC> remoteControl {
            #adoc part commandReceiver :> CommandReceiver { port :>> rf : UavLinks::RfPort; }
            #adoc part dataReceiver :> DataReceiver { port :>> rf : UavLinks::RfPort; }
        }
        interface commandLink connect (uav.commandAntenna.rf, remoteControl.commandReceiver.rf);
        interface dataLink connect (uav.dataAntenna.rf, remoteControl.dataReceiver.rf);

        view systemInterfaces {
            expose uavSystem;
            render asInterconnectionDiagram;
        }
    }
}
```

The remaining files are `payloads.sysml` (a generic `Payload`, a
`CameraPayload` specialising it, and the `PayloadRadio` module) and
`links.sysml` (the `RfPort`, `ConsolePort`, `CanPort` and `PowerPort`
definitions).

`model/libraries/Adoc.sysml` is the `#adoc` documentation library: writing
`#adoc` on a part, action, requirement or interface annotates it with the
library's `AdocMetadata` metadata definition, and the annotation's base type
makes the element specialize the library's abstract definition of its kind —
or, for a usage, subset the plural feature typed by it — and inherit that
definition's asciidoc page skeleton, so an annotated element's page documents
itself without the model writing any representation:

```sysml
#adoc part powerPack;              // the annotation alone gives it the skeleton
#adoc part battery :> powerPack;   // and subsetting passes it on
```

The example uses it: every part, interface and requirement in `model/` is
annotated `#adoc`; only `uavSystem` and `uav` add a bespoke representation of
their own on top.

Run it and open the result:

```sh
bin/sysml-publish -api localhost:50051    # reads ./model, writes ./site
xdg-open site/index.html              # or open it in any browser
```

(Or run `bin/sysml-publish -api local` and skip starting the service yourself:
the tool starts one for the run and stops it after.)

You get 75 pages, one per documented element plus the empty package ancestors,
arranged as the model's containment tree:

- `site/UavDefinitions/UavPart/index.html`, titled "UavPart (up)": the
  abstract part template whose `AdocPart` skeleton every part inherits.
- `site/System/uavSystem/uav/becPower/index.html`: a power interface
  documented by `#adoc` alone — the library's interface skeleton, its two
  ends linked to their pages.
- `site/System/flightEndurance/index.html`: a requirement documented by
  `#adoc`: the skeleton composed of the requirement macros — satisfied by
  `uav`, the `calmAir` assumption, and `missionDistance` derived from it.
- `site/UavDefinitions/Battery/index.html`: the battery part with its
  electrical data, and `site/System/uavSystem/uav/battery/index.html`: the
  system's battery, the same skeleton with the values filled in (mass 8 kg,
  capacity 22 A*h, voltage 50.4 V).
- `site/System/uavSystem/uav/index.html`, titled "uav (U1)": the air vehicle.
  It shows its own representation first — the flight data, its 12 internal
  interfaces and an avionics diagram — then the inherited `AdocPart` skeleton:
  its properties, members and interfaces. The values speak about the air
  vehicle: mass 50 kg, range 135000 m.
- `site/System/uavSystem/uav/wing/index.html`, titled "wing (W)": span 5 m,
  area 1.5 m², mean chord 0.3 m, aspect ratio 16.7, and the composite
  `size` value as `[composite]` with a warning.
- `site/System/uavSystem/uav/canBusLink/index.html`: the CAN bus interface and
  its five ends: the flight controller, IMU, GPS, payload radio and motor
  controller.
- `site/System/uavSystem/uav/powerDistribution/index.html`,
  `.../bec/index.html` and `.../motorController/index.html`: the power line,
  from the battery to the BEC and the motor controller.
- `site/System/uavSystem/uav/payloadRadio/index.html`: the payload radio,
  linked to the payload, the data antenna, the CAN bus and the BEC.
- `site/System/uavSystem/commandLink/index.html`: one of the three interface
  pages. Its figure frames the whole system and draws the command link from
  the UAV's antenna to the ground receiver.
- `site/System/uavSystem/index.html`, titled "uavSystem (us)": the system's
  metadata table, its three interfaces, its system diagram and its parts
  table.

`sysml-fig` needs an interface, or a part with an owned port. The part pages
in the example no longer ask for a figure — their skeleton is the library's —
and only the four interface pages draw one. A part without ports that does ask
for a figure leaves a placeholder and logs a warning; the run still succeeds.

### Example output

[`docs/example/`](docs/example/) holds the site generated from the full
[`model/`](model/), committed so you can look before building anything:

- [landing page](docs/example/index.html)
- [UavPart](docs/example/UavDefinitions/UavPart/index.html): the abstract part
  whose skeleton every part inherits
- [uavSystem](docs/example/System/uavSystem/index.html): the whole system,
  with both views
- [uav](docs/example/System/uavSystem/uav/index.html): its own representation
  first, then the inherited skeleton, with its 12 internal interfaces and
  avionics diagram
- [wing](docs/example/System/uavSystem/uav/wing/index.html): the geometry and
  the composite `size`
- [battery](docs/example/System/uavSystem/uav/battery/index.html): the
  skeleton with the battery's technical data
- [commandLink](docs/example/System/uavSystem/commandLink/index.html): the
  interface figure
- [canBusLink](docs/example/System/uavSystem/uav/canBusLink/index.html): the
  CAN bus and its five ends
- [powerDistribution](docs/example/System/uavSystem/uav/powerDistribution/index.html):
  the power line, with the BEC and the motor controller
- [payloadRadio](docs/example/System/uavSystem/uav/payloadRadio/index.html):
  the payload radio and its four links
- [CameraPayload](docs/example/Payloads/CameraPayload/index.html): a payload
  part specialising the generic one

Open them from a clone in a browser (`xdg-open docs/example/index.html`): a
repository browser such as GitHub shows HTML files as source, not as pages.
After changing the model or the tool, regenerate them with:

```sh
bin/sysml-publish -api local -model model -out docs/example   # in a clone
```

## Requirements and building

You need Ruby 3.4 or newer, [Bundler](https://bundler.io) and a running
sysml-grpc service (see [Quick start](#quick-start)). The gems — Asciidoctor,
the gRPC client — are installed by `bundle install`; the sysml-grpc service
itself is a Go program from the OpenSysML repository.

Run the tool from a clone:

```sh
git clone https://github.com/rolling-robot/sysml-publisher.git
cd sysml-publisher
bundle install            # the gems, into vendor/bundle
bin/sysml-publish -api localhost:50051
bundle exec rake test     # optional: starts a sysml-grpc and runs the fixtures through it
```

`bin/sysml-publish` is a launcher that puts `lib/` on Ruby's load path;
it needs no installation step.

### Renderers' dependencies (optional)

Everything renders without extra programs but the two that need one, and
those degrade exactly as documented: a missing `dot` fails that macro's
rendering, a missing draw.io shows the rendering's source instead of an
image.

- **Graphviz `dot`** — needed by `sysml-view`'s default renderer (the
  diagram and every table view). Debian/Ubuntu:
  `sudo apt install graphviz`; macOS: `brew install graphviz`.
  On Ubuntu the layout plugins are split out of the base package, and
  OpenSysML's view DOT asks for the `neato` layout (it lays the view out
  on the service and lets Graphviz draw the pre-positioned nodes), so a
  view that works everywhere else can fail here with
  `dot: Error: Layout type: "neato" not recognized` — install the plugin
  beside the base package:
  `sudo apt install libgvplugin-neato-layout8`. Other distributions
  usually ship the plugins with `graphviz` itself.
- **draw.io's export** — needed only by `renderer=drawio`. Install the
  [draw.io desktop application](https://github.com/jgraph/drawio-desktop/releases)
  (a `.deb` on Debian/Ubuntu; its export command is what runs). On a
  display-less server the export needs a virtual display: wrap it, as in
  a two-line script `#!/bin/sh\nexec xvfb-run -a drawio "$@"`, and name
  the script with `-drawio CMD` (the extension's `drawioPath`).
- **`mermaid`, `plantuml`, `d2`** — nothing to install: mermaid is drawn
  in the browser by the site's own `mermaid.js`, plantuml and d2 are
  shown as their source.
- The **sysml-grpc service** itself is a Go program from the OpenSysML
  repository (see [Quick start](#quick-start)) — a Go toolchain to build
  it, or a service someone else serves.

## Documenting the model

Documentation lives in the model, in textual representations whose language is
`asciidoc` or `adoc` (any letter case):

```sysml
part def Pump {
    rep language "asciidoc"
        /*
        = Pump

        Moves coolant through the loop. See the sizing notes below.
        */
}
```

The body between `/*` and `*/` is ordinary [AsciiDoc](https://docs.asciidoctor.org/asciidoc/latest/):
headings, lists, tables, admonitions, source blocks and so on. An element may
have several representations; they appear on its page in the order they are
declared.

A `doc` comment is not a page on its own: it is the element's description,
which a representation can include with the `sysml-doc::[]` macro. Doc comments
are AsciiDoc too.

Representations in other languages (`rep language "markdown"`, ...) are skipped
with a warning.

## Which elements get pages

- **Documented elements**: an element gets a page when it has an AsciiDoc
  representation of its own, or inherits one.
- **Inherited representations**: definitions and usages inherit the
  representations of what they specialize: a usage those of its type
  (`part wing : UavPart`), a definition those of its supertypes
  (`part def Sport :> Wheel`), a usage those of what it subsets or redefines,
  at any depth. A page shows its own representations first, then the
  inherited ones, nearest first, each once, with no label saying where they
  come from.
- **Empty pages for ancestors**: a package or other element that has no
  documentation but contains documented elements gets a page with only its
  name, so the tree has no gaps. Branches with nothing documented in them are
  left out.
- **Unnamed elements** (such as `part : Wheel;`) are called "Unnamed", their
  page folders are `unnamed-1`, `unnamed-2`, ... among their siblings, and the
  tool warns about each one.

## Page titles

A page's title is the document title (the `= Title` line at the top) of the
first of its representations that has one. Macros in it are resolved for the
page, so `= Wheel: sysml-name:[]` gives each wheel its own title.

- A page whose representations have no title is called `untitled-1`,
  `untitled-2`, ... among its siblings.
- When siblings end up with the same title, later ones get a suffix: `Same`,
  `Same-2`, `Same-3`.
- The title is shown as the page heading, in the browser tab and in the
  sidebar. The representation that supplied it does not repeat it; titles of
  further representations stay in their text.
- Empty ancestor pages are titled with the element's name.

Titles never move pages: folders follow element names (see below), so retitling
a representation keeps every link working.

## The generated site

The tree, shortened to the pages the example discusses:

```
site/
├── index.html                      landing page: the whole tree
├── Adoc/                           the #adoc library's own pages
│   ├── index.html                  page of the Adoc package
│   ├── AdocPart/index.html         the part skeleton's definition
│   ├── AdocRequirement/index.html
│   └── adocParts/index.html        the plural feature, typed by AdocPart
├── UavDefinitions/
│   ├── index.html                  page of UavDefinitions
│   ├── UavPart/index.html          page of UavDefinitions::UavPart
│   ├── Battery/index.html          page of UavDefinitions::Battery
│   ├── PowerDistribution/index.html
│   ├── Bec/index.html
│   └── MotorController/index.html
├── UavKinds/
│   ├── index.html                  page of UavKinds
│   └── uav/index.html              page of UavKinds::uav
├── Payloads/
│   ├── Payload/index.html          page of Payloads::Payload
│   ├── CameraPayload/index.html    page of Payloads::CameraPayload
│   └── PayloadRadio/index.html     page of Payloads::PayloadRadio
├── System/
│   ├── index.html                  page of System
│   └── uavSystem/
│       ├── index.html              page of System::uavSystem
│       ├── uav/
│       │   ├── index.html          page of System::uavSystem::uav
│       │   ├── wing/index.html     page of ...::uav::wing
│       │   ├── canBusLink/index.html
│       │   ├── powerDistribution/index.html
│       │   ├── bec/index.html
│       │   ├── motorController/index.html
│       │   ├── payloadRadio/index.html
│       │   └── becPower/index.html  a power interface, documented by #adoc
│       ├── remoteControl/index.html
│       ├── commandLink/index.html
│       ├── flightEndurance/index.html  a #adoc requirement
│       ├── missionDistance/index.html
│       └── rechargeTime/index.html
├── assets/                         asciidoctor.css, layout.css, sidebar.js,
│                                   sort.js, mermaid.min.js when a page
│                                   shows a figure, and Material Icons' and
│                                   Material Symbols' fonts (with licences)
│                                   when a page shows an icon in them
└── .sysml-publish                  marker: this folder was written by the tool
```

- The page of `A::B::C` is `site/A/B/C/index.html`. A page keeps its path when
  unrelated parts of the model change (except the numbered `unnamed-N`
  folders).
- Beside the marker, the run writes `site.json`, a machine-readable
  description of the site: the landing page, and every page with its element,
  name, URL path and the location of its representation in the model files.
  Tools that watch the model — a live preview in an editor, say — read it to
  sync a document with its page.
- Every page has the whole tree as a sidebar on the left, with the current
  page marked; items with children are collapsible, and the browser
  remembers which ones you opened.
- An element can give its page an icon in the sidebar with the `@Publisher`
  metadata (`icon = "settings"`, `iconColor = "#0f62fe"`), and the elements
  that specialize it show the same icon; the site carries the Material Icons
  font, or Material Symbols when an icon names it, only when a page shows
  one. See [docs/macros.adoc](docs/macros.adoc) and, for the fonts' source
  and licences, [Third-party assets](#third-party-assets).
- All links are relative, so the site works from `file://`, from any web
  server, and from any sub-path.
- With `baseURL` configured, every page also carries a canonical link naming
  its absolute URL under it (see [Configuration file](#configuration-file)).
- **The output folder is replaced on every run**, so pages of removed elements
  disappear. To protect your files, the tool only replaces a folder that is
  empty, does not exist, or carries the `.sysml-publish` marker from an earlier
  run; it refuses any other folder.

## Macros

Macros are written in the representation's AsciiDoc and are replaced by data
from the model. They always describe the **page's element**: on a page that
shows an inherited representation, they speak about that page's element, not
the element that owns the representation.

| Macro | Kind | Replaced by |
|---|---|---|
| `sysml-name:[<element>]` | inline | the element's name |
| `sysml-name:@<metadata>::<attribute>[]` | inline | the name of metadata on the element, or of its attribute |
| `sysml-qualified-name:[<element>]` | inline | its qualified name, `System::uavSystem::uav::wing` |
| `sysml-short-name:[<element>]` | inline | its short name, the `<W>` in `part def <W> Wheel` |
| `sysml-rep:[<element>][<language>]` | inline | the body of the element's representation in another language, read as inline AsciiDoc: its markup processed, its literal text escaped |
| `sysml-rep::[<element>][<language>]` | block | the body of the element's representation in that language, read as AsciiDoc: its markup renders and the macros in it run and describe the page's element |
| `sysml-value:<attribute>[]` | inline | the attribute's value with its unit, `8 kg`; also another element's attribute (`System::uavSystem::uav::battery`) by a qualified or relative name, or a feature chain (`battery.voltage`); a metadata attribute: `@m::owner` |
| `sysml-doc::[<element>][]` | block | the element's `doc` comments |
| `sysml-member-list::[]` | block | a list of the element's members with their types (the page's element without a target) |
| `sysml-member-list::<element>[filter=<expression>]` | block | the element's members the element-filter expression admits, as `expose` judges one: `@SysML::PartUsage` for the part usages (`@T` is conformance), `@tag` for the members carrying that metadata (`filter` is also the second positional attribute); without the interface usages: `filter="@SysML::PartUsage and not @SysML::InterfaceUsage"` — conformance is what makes an interface usage a `PartUsage`, so negation is the tool (for every connection omitted, `not @SysML::ConnectionUsage`) |
| `sysml-derived-from::[<requirement>][]` | block | the requirements a requirement derives from |
| `sysml-derives::[<requirement>][]` | block | the requirements derived from it |
| `sysml-satisfied-by::[<requirement>][]` | block | what satisfies it: each `satisfy`'s `by` feature, else the part the satisfy belongs to |
| `sysml-satisfies::[<element>][]` | block | the reverse: the requirements the element satisfies, each with its documentation (`doc=false` hides it) |
| `sysml-assumptions::[<requirement>][]` | block | its `assume constraint` members, as `name: doc` |
| `sysml-catalog::[]` | block | on a view's page, a table of the elements the view exposes that carry the view's filter metadata: a Name column and one per metadata attribute |
| `sysml-iface-ends::[<interface>][depth=<n>\|all][name=short\|long]` | block | the ends of an interface or connection, source first: `engine.air`; `depth` shows the last n segments of the port's qualified path (`engine::air`), `all` all of it; `name=long` names each segment by its name (short names are the default) |
| `sysml-ifaces::[<element>][name=short\|long]` | block | the interfaces and connections the element's ports are on: `i1 -> y`, or `i3 -> y, z` for the other parts |
| `sysml-metadata-table::<metadata def>[]` | block | a table of that metadata's attributes on the element |
| `sysml-value-table::[<element>][filter=<expression>]` | block | a table of the element's attributes and their values, its own first then those it inherits (the page's element without a target); `filter` keeps the rows the element-filter expression admits, as `sysml-member-list`'s does |
| `sysml-view::[<view>][renderer=dot\|mermaid\|plantuml\|d2\|drawio]` | block | the view as OpenSysML renders it, in the renderer named: `dot` (the default) as an SVG picture, laid out by Graphviz's `dot`; `mermaid` in a `pre` the site's mermaid.js draws; `plantuml` and `d2` as a listing of their source; `drawio` as an SVG picture drawn by draw.io's export, its source where the machine has none. A table view is shown as a table by `dot` only |
| `sysml-fig::[<element>][]` | block | a Mermaid figure of an interface or a part: an interface's ends' common ancestor as the frame with an edge per pair of ends, or a part with its owned ports and the connections they are on; a part without ports fails with a placeholder |

Inline macros go anywhere in text; block macros go on a line of their own.
Without a target, `sysml-name`, `sysml-qualified-name`, `sysml-short-name`,
`sysml-doc`, `sysml-rep`, `sysml-value-table` and the four requirement macros
describe the page's element; give them an element (`sysml-name:battery[]`,
`sysml-doc::UavDefinitions::UavPart[]`) to describe that one instead.

The eight list macros — `sysml-member-list`, `sysml-iface-ends`,
`sysml-ifaces`, `sysml-derived-from`, `sysml-derives`, `sysml-satisfied-by`,
`sysml-satisfies` and `sysml-assumptions` — also take a `rep` attribute
(first positional: `sysml-member-list::[adoc]`): each list item's text is
then the item element's representation in that language, read as inline
AsciiDoc — its own representation, else the nearest inherited one; an
element without one keeps the default item text, and the macro warns. On
`sysml-satisfies`, `rep` overrides `doc`.
Where a macro takes an element, name it as SysML would: by qualified name,
by a name relative to the page's element, or by a name only one element has;
short names work in every part of a name (`UavDefinitions::up` for
`UavDefinitions::UavPart`).

```sysml
part def Pump {
    attribute flowRate = 50 [L/min];
    port inlet : FluidPort;
    port outlet : FluidPort;
    rep language "asciidoc"
        /*
        = Pump sysml-short-name:[]

        sysml-doc::[]

        Flow rate:: sysml-value:flowRate[]

        == Members

        sysml-member-list::[]
        */
}
```

On `Pump`'s page this gives the heading "Pump P1" (if `Pump` is declared
`part def <P1> Pump`), the doc comment, "Flow rate: 50 L/min", and the list
flowRate, inlet (FluidPort), outlet (FluidPort).

A requirement's page is composed the same way: the requirement states its page
in its own representation, and one small macro per relationship fills it in:

```sysml
requirement <'R-1'> cruiseRange {
    rep language "asciidoc"
        /*
        = Cruise range

        sysml-doc::[]

        == Assumptions
        sysml-assumptions::[]

        == Satisfied by
        sysml-satisfied-by::[]
        */
    doc /* The vehicle shall cruise 135000 m. */
    assume constraint massKnown {
        doc /* The take-off mass is known to 1 kg. */
    }
}

connection deriveLongRange : DerivationConnections::Derivation
    connect cruiseRange to longRange;
```

The page of `cruiseRange` shows its doc, the assumption
"massKnown: The take-off mass is known to 1 kg.", and the satisfying parts;
on `longRange`'s page, `sysml-derived-from::[]` shows `cruiseRange`. Leave a
section out by not writing its macro, order them, and interleave your own
prose.

The full reference, with every option, rule and example, is
[docs/macros.adoc](docs/macros.adoc).

### Using the macros in another Ruby program

The macros are plain Ruby (`lib/sysml_publisher/macros.rb`, no internal
dependencies), so another Ruby tool can put model data into its own
AsciiDoc. It loads the model through the same packages the CLI uses, and
tells the macros where its pages are, for links:

The `sysml-publish` command can load macros of your own the same way:
`-macros FILE` — which may be given several times — (or `macros.file` in
the config file, a string or an array of them) names Ruby files that are
evaluated once per run with the macros' registry as their context, so
they register macros with `inline` and `block` and they render on the
site's pages like the built-ins. Any name is allowed — `sysml-*`
included — except one the tool's macros already use; each file must
exist, and an error in one fails the run.

```ruby
require "sysml_publisher"

# the model: a folder sent to a sysml-grpc service, parsed and held there
model = SysmlPublisher::ModelFolder.new(dir: "model", api: "localhost:50051").load
begin
  # an Asciidoctor extension registry, the macros on it; pages answers
  # href(from_id, to_id) -> [href, ok], or pass pages: nil to link nothing
  registry = Asciidoctor::Extensions.create
  macros = SysmlPublisher::Macros.register(registry, model: model,
                                           pages: pages, warn: method(:puts))
  html = Asciidoctor.convert(body, safe: :secure,
                             attributes: { SysmlPublisher::Macros::AttrElement => element_id },
                             extension_registry: registry)
ensure
  model.close
end
```

A complete, runnable version is
[test/example_test.rb](test/example_test.rb), written as another program
would write it.

`register` returns the macros' `Registry`, which also registers macros of
your own (`Registry#inline`, `Registry#block`). They behave like the
`sysml-*` ones: the body gets a `Call` with the page's element, the target
read as `sysml-name` reads it, links to your pages, evaluation and
warnings, and a raised error leaves a placeholder and a warning instead of
stopping the conversion:

```ruby
macros.inline("my-mass") { |c|
  id = c.target.empty? ? c.element.id : c.name_target
  v = c.evaluate("mass")                        # evaluated with it as the subject
  c.link_to(id, CGI.escapeHTML(SysmlPublisher::Macros::Values.format_value(v).first))
}
```

Names starting with `sysml-` are reserved for this tool's macros.

## Configuration file

A `sysml-publish.toml` in the working directory (or the file `-config` names)
names the folders and the site's metadata. A flag you give wins over the file,
and the file over the built-in defaults:

```toml
[source]
dir = "model"                # the model folder (the -model default)
api = "localhost:50051"      # the SysML service's address (the -api flag)

[site]
dir = "site"                 # the output folder (the -out default)
title = "UAV documentation"          # the site's title: landing page, sidebar, browser tabs
baseURL = "https://example.com/uav/"  # the URL the site is published under

[macros]
file = "macros.rb"           # a Ruby file of macros of your own (the -macros
                             # flag); an array of them loads each in order:
                             # file = ["macros.rb", "more.rb"]
```

A commented example to copy is [`docs/sysml-publish.toml`](docs/sysml-publish.toml).

- Paths are relative to the working directory, like the flags' values are.
- Without the file (or without a key in it), the flags and defaults apply:
  `./model`, `./site`, the title "Model documentation". The service's
  address has no default: `-api` or `[source] api` must name one.
- `baseURL` must be an absolute URL. When it is set, every page carries
  `<link rel="canonical" href="…">` naming that page's URL under it; the
  links between pages stay relative, so the site still opens from disk.
- These seven keys are the only ones; any other key is a usage error, so a
  misspelled one is reported instead of silently ignored.
- `sysml-publish.toml` found by name may be absent; a file named with
  `-config` must exist.

## Command line

```
sysml-publish -api ADDR [-config FILE] [-model DIR] [-out DIR] [-serve PORT] [-v] [-log-format text|json] [-dot CMD] [-macros FILE]
```

| Flag | Default | Meaning |
|---|---|---|
| `-api ADDR` | none — required | address of the sysml-grpc service that parses the model and answers the reads, spelled as `localhost:50051` or `https://sysml.example.com`; `local` starts one for the run (from `PATH` or built from the OpenSysML repository) and stops it after; the service's bearer token is read from `$OPENSYSML_GRPC_TOKEN` |
| `-config FILE` | `sysml-publish.toml` in the working directory, if present | the [configuration file](#configuration-file) |
| `-macros FILE` | none | a Ruby file of [macros of your own](#using-the-macros-in-another-ruby-program), evaluated once per run with the macros' registry as its context (CLI-10); may be given several times, each file loading after the one before; each file must exist, and an error in one fails the run |
| `-model DIR` | `./model` | folder with the model; every `*.sysml` and `*.kerml` file in it, searched recursively, is read as one model, so references across files work; hidden files and folders (`.git`, editor lock files) are skipped |
| `-out DIR` | `./site` | folder to write the site to; replaced on every run |
| `-serve PORT` | none | [live preview](#live-preview): publish once, serve the site folder on PORT with a small HTTP server (WEBrick), and republish whenever a model file changes; a republish that fails keeps the published site and logs why; with no `baseURL` in the config, the pages' canonical links point at `http://localhost:PORT/`; the server stops on Ctrl-C or SIGTERM, and the run then ends 0 with the site published |
| `-v` | off | also report how long each stage and each page took |
| `-log-format` | `text` | `text` for people, `json` for one JSON object per line, for CI and log tools |
| `-dot CMD` | `dot` from `PATH` | Graphviz's `dot` command, which lays out a `sysml-view` whose renderer is `dot` (the default); the other renderers, and a table view, need no program |

Everything the tool reports goes to stderr as log records (here for the UAV
model, with the composite warning):

```
level=INFO msg="model loaded" folder=model files=6 elements=465 warnings=0 duration=1.183030729s
level=INFO msg="page written" element=System::uavSystem::uav::wing empty=false path=docs/example/System/uavSystem/uav/wing/index.html
level=WARN msg="model/libraries/Adoc.sysml:52: System::uavSystem::uav::wing: sysml-value-table::[]: size is composite; shown as [composite]"
level=INFO msg="site published" pages=75 landing=docs/example/index.html duration=53.126944683s
```

Exit status:

| Status | Meaning |
|---|---|
| 0 | the site was written (possibly with warnings); in live preview, also the server stopped well |
| 1 | the run failed; nothing was written |
| 2 | wrong command-line usage, a problem in the config file (an unknown key, a `baseURL` that is not an absolute URL, a missing `-config` file) |
| 130 | interrupted with Ctrl-C or SIGTERM; nothing was written. In live preview the server owns the signals: stopping it is a normal stop (exit 0); only a Ctrl-C that lands during a publish is an interrupted run |

## Live preview

`-serve PORT` publishes the site once, then serves the site folder on that
port with a small HTTP server (WEBrick), while a watcher republishes the
site whenever a model file changes — the same `*.sysml`/`*.kerml` walk a
publish reads, polled every two seconds, so no inotify is needed. It is
how a model is written with the pages in view:

```
bin/sysml-publish -api local -serve 8080        # ./model -> ./site, then http://localhost:8080/
```

A model that stops parsing keeps the last good site: the failed
republish is logged as a warning (the model's errors among them), the
server keeps serving what was published, and fixing the model
republishes for real. Only the first publish can fail the run — before
anything is served. The pages' canonical links point at the preview
itself (`http://localhost:PORT/`) when the configuration file sets no
`baseURL`; a `baseURL` in the file wins (CFG-5). Ctrl-C stops the
server and the run ends 0 with the
site published (CLI-11); in the Docker image the same flag previews a
mounted model in a mounted site folder:

```
docker run --rm -p 8080:8080 -v "$PWD/model:/model:ro" -v "$PWD/site:/site" \
  sysml-publisher -api local -model /model -out /site -serve 8080
```

## Editor preview (VS Code)

[editors/vscode/](editors/vscode/) holds a VS Code extension around this
pipeline: it runs the publisher **in-process, under WASM Ruby** — the
extension package is self-contained (the tool's Ruby modules,
Asciidoctor and the Connect client bundled; no Ruby or gems to
install). The external pieces are the sysml-grpc service the model is
parsed by, which the extension starts and stops itself, and — for
`sysml-view` — the Graphviz `dot` and draw.io's export that its
renderer bridge runs where the WASM engine cannot
([the extension's dependencies](editors/vscode/README.md)). It opens
the site beside the editor in a panel, follows the active editor's
document and its caret through the site manifest (`site.json`, PT-7),
and puts the model's errors and warnings into the Problems panel. Its
commands, settings, tests and packaging are documented in
[editors/vscode/README.md](editors/vscode/README.md).


## Errors and warnings

**Stop the run, write nothing, exit 1:**

- errors in the model, each reported with its location
  (`msg="model error" diagnostic="model/bad.sysml:2:14: ..."`);
- a model folder with no model files;
- an output folder that is not empty and was not written by the tool.

**Warn and carry on:**

- a macro that cannot do what it was asked (an attribute or metadata def the
  model does not have, an element name that is unknown or names several
  elements): the page shows a placeholder with the macro and the problem,
  and the warning names the file and line where the macro is written, the
  page and the macro (`model/parts.sysml:5: Model::pd: sysml-value:mas[]:
  ...`); every failing macro on every page is reported;
- Asciidoctor's own warnings about a representation, such as a skipped
  section level, with the page's element and the model line
  (`msg="asciidoc: section title out of sequence: ..." element=Model::pd
  location=model/parts.sysml:7`);
- a representation in another language than AsciiDoc;
- an unnamed element with a page;
- a `sysml-value` or a `sysml-value-table` row whose attribute is composite
  (made of attributes of its own), shown as `[composite]`; one warning per
  page and macro;
- a `sysml-fig` target that is a part without an owned port, shown as a
  placeholder; one warning per page and macro;
- a model with no documented elements at all: only the landing page is
  written, and the run still succeeds.

## Limitations

This is a first version.

- A line written directly under a representation's document title is
  Asciidoctor's document-header metadata, not content: write a blank
  line after the title.
- Models are read from files only; reading from a SysML v2 API server is
  planned.
- Views (`sysml-view`) are rendered by OpenSysML in process in the renderer
  named; the default `dot` is laid out by Graphviz, which must be installed
  where the site is built — with the `neato` layout plugin on an Ubuntu
  split-package install (see
  [Requirements and building](#requirements-and-building)) —, `mermaid` is
  drawn in the browser, `plantuml` and `d2` are shown as their source, and
  `drawio` is an image where draw.io's export runs, its source where the
  machine has none.
- A failing macro leaves a placeholder and a warning; the run carries on.
- The tool reads models through OpenSysML's SysML v2 API queries and element
  reads, which are not in an OpenSysML release yet: it is built against a
  development commit of OpenSysML.

## Third-party assets

The site carries these files unmodified; each keeps its own licence.

- `assets/material-icons.woff2` — **Material Icons**, font version 1.017
  (`Copyright 2018 Google, Inc.`), Apache License 2.0, its text shipped as
  `material-icons.LICENSE`. Copied from Google Fonts' CSS API,
  `https://fonts.googleapis.com/icon?family=Material+Icons`, which serves
  `https://fonts.gstatic.com/s/materialicons/v145/flUhRq6tzZclQEJ-Vdg-IuiaDsNc.woff2`
  (md5 `53436aca8627a49f4deaaa44dc9e3c05`, fetched 2026-12-05). The glyphs
  and their names are shown at <https://fonts.google.com/icons> (font
  family: Material Icons); the upstream sources are Google's
  [material-design-icons](https://github.com/google/material-design-icons).
  Names are checked against `lib/sysml_publisher/material-icons.txt`.
- `assets/material-symbols.woff2` — **Material Symbols Outlined**, the
  variable font (axes `FILL`, `GRAD`, `opsz`, `wght`), font version 2.987
  (`Copyright 2026 Google LLC`), Apache License 2.0, its text shipped as
  `material-symbols.LICENSE`. Copied from Google Fonts' CSS API,
  `https://fonts.googleapis.com/css2?family=Material+Symbols+Outlined:opsz,wght,FILL,GRAD@20..48,100..700,0..1,-50..200`,
  which serves
  `https://fonts.gstatic.com/s/materialsymbolsoutlined/v389/kJEhBvYX7BgnkSrUwT8OhrdQw4oELdPIeeII9v6oFsI.woff2`
  (md5 `c5cd6c3dff88fa5f9cd0fa1c5691f3c2`, fetched 2026-12-05). Names are
  checked against `lib/sysml_publisher/material-symbols.txt`, the font's own
  ligature table.
- `assets/mermaid.min.js` — [Mermaid](https://mermaid.js.org) 12.3.0, MIT.
- `assets/asciidoctor.css` — the Asciidoctor default stylesheet, MIT.

## Further reading

- [docs/macros.adoc](docs/macros.adoc): the macro and sidebar-icon
  reference.
- [requirements.org](requirements.org): the requirements, decisions and open
  questions, with the IDs the code and tests refer to.
- [AGENTS.md](AGENTS.md): how the program is built, for anyone changing it.
