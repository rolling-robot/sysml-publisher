// The integration test's model: one small package, one documented part.
package P {
  private import Views::*;
  private import StandardViewDefinitions::*;

  part def Wheel {
    rep language "adoc" /* = Wheel page

    Wheels roll.
    */
  }

  // EX-9: a view the preview renders — the service-written renderers
  // (mermaid here) are only RenderView calls, no programs; the page's
  // mermaid.js draws the pre. The dot and drawio renderers need
  // programs (EX-10's bridge).
  part S {
    part w;
    // The view the rep shows: S itself and its parts, connected.
    view vw {
      expose S;
      render asInterconnectionDiagram;
    }
    rep language "adoc" /* = S page

    sysml-view::vw[renderer=mermaid]

    sysml-view::vw[renderer=dot]

    sysml-view::vw[renderer=drawio]
    */
  }
}
