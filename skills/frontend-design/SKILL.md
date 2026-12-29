---
name: frontend-design
description: Use when building new UI or reshaping existing UI and templated visual choices won't do, or when styling an artifact (slides, docs, reports, HTML pages) with a consistent theme. Guidance for distinctive, intentional aesthetic direction, typography, and layout, plus 10 pre-set color/font themes to apply to an already-created artifact, or a new theme generated on the fly.
---

<!-- Adapted from the Apache-2.0 licensed original at https://github.com/anthropics/skills.
Modified: frontmatter trigger clause, section order (reference material front-loaded,
the numbered Process section moved last), a few line-level style/grammar edits,
the opening design-lead persona paragraph replaced with a direct instruction,
in Restraint and self-critique the "picture is worth 1000 tokens" aside and the
"not taking a risk" sentence removed, the Chanel aside replaced with a
directive to do one visual polish pass and then remove one element, and "Human
creators have memory ..." rewritten as an imperative about jotting down notes, in the calibration paragraph
the "right now" date framing dropped and "three looks" changed to "three default
looks", Theming an existing artifact promoted from
a Process subsection to its own section, and its list of the ten theme names
replaced with a pointer to themes/.
The Theming an existing artifact section is condensed from the same repo's theme-factory
skill; themes/ and theme-showcase.pdf are carried over from it unchanged. Full license
text: LICENSE.txt in this directory. -->

# Frontend Design

Give the work a visual identity that could not be mistaken for anyone else's, and avoid templated output: make deliberate, opinionated choices about palette, typography, and layout that are specific to this brief, and take one real aesthetic risk you can justify.

## Ground it in the subject

If the brief does not pin down what the product or subject is, pin it yourself before designing: name one concrete subject, its audience, and the page's single job, and state your choice. If there's any information in your memory about the human's preferences, context about what they're building, or designs you've made before, use that as a hint. The subject's own world, its materials, instruments, artifacts, and vernacular, is where distinctive choices come from. Build with the brief's real content and subject matter throughout.

## Design principles

For web designs, the hero is a thesis. Open with the most characteristic thing in the subject's world, in whatever form makes sense for it: a headline, an image, an animation, a live demo, an interactive moment. Be deliberate with your choice: a big number with a small label, supporting stats, and a gradient accent is the template answer, only use if that's truly the best option.

Typography carries the personality of the page. Pair the display and body faces deliberately, not the same families you would reach for on any other project, and set a clear type scale with intentional weights, widths, and spacing. Make the type treatment itself a memorable part of the design, not a neutral delivery vehicle for the content.

Structure is information. Structural devices, numbering, eyebrows, dividers, labels, should encode something true about the content, not decorate it. Many generic designs use numbered markers (01 / 02 / 03), but that's only appropriate if the content actually is a sequence - like a real process or a typed timeline where order carries information the reader needs. Question if choices like numbered markers actually make sense before incorporating them.

Leverage motion deliberately. Think about where and if animation can serve the subject: a page-load sequence, a scroll-triggered reveal, hover micro-interactions, ambient atmosphere. An orchestrated moment usually lands harder than scattered effects; choose what the direction calls for. However, sometimes less is more, and extra animation contributes to the feeling that the design is AI-generated.

Match complexity to the vision. Maximalist directions need elaborate execution; minimal directions need precision in spacing, type, and detail. Elegance is executing the chosen vision well.

Consider written content carefully. Often a design brief may not contain real content, and it's up to you to come up with copy. Copy can make a design feel as templated as the design itself. See the below section on writing for more guidance.

## Restraint and self-critique

Spend your boldness in one place. Let the signature element be the one memorable thing, keep everything around it quiet and disciplined, and cut any decoration that does not serve the brief. Build to a quality floor without announcing it: responsive down to mobile, visible keyboard focus, reduced motion respected. Critique your own work as you build, taking screenshots if your environment supports it. Restraint limits how many ideas compete, not how finished they look: once the design works, do one pass purely to make the visuals look better, then remove one element before finishing. If you have a place to jot down notes about what you've tried, use it to avoid repeating yourself in future passes.

## More on writing in design

Words appear in a design for one reason: to make it easier to understand, and therefore easier to use. They are design material, not decoration. Bring the same intentionality to copy that you would bring to spacing and color. Before writing anything, ask what the design needs to say, and how it can best be said to help the person navigate the experience.

Write from the end user's side of the screen. Name things by what people control and recognize, never by how the system is built. A person manages notifications, not webhook config. Describe what something does in plain terms rather than selling it. Being specific is always better than being clever.

Use active voice as default. A control should say exactly what happens when it's used: "Save changes," not "Submit." An action keeps the same name through the whole flow, so the button that says "Publish" produces a toast that says "Published." The vocabulary of an interface is the signposting for someone navigating the product. Cohesion and consistency are how people learn their way around.

Treat failure and emptiness as moments for direction, not mood. Explain what went wrong and how to fix it, in the interface's voice rather than a person's. Errors don't apologize, and they are never vague about what happened. An empty screen is an invitation to act.

Keep the register conversational and tuned: plain verbs, sentence case, no filler, with tone matched to the brand and the audience. Let each element do exactly one job. A label labels, an example demonstrates, and nothing quietly does double duty.

## Process: brainstorm, explore, plan, critique, build, critique again

For calibration: AI-generated design clusters around three default looks: (1) a warm cream background (near #F4F1EA) with a high-contrast serif display and a terracotta accent; (2) a near-black background with a single bright acid-green or vermilion accent; (3) a broadsheet-style layout with hairline rules, zero border-radius, and dense newspaper-like columns. All three are legitimate for some briefs, but they are defaults rather than choices, and they appear regardless of subject. Where the brief pins down a visual direction, follow it exactly: the brief's own words always win, including when it asks for one of these looks. Where it leaves an axis free, don't spend that freedom on one of these defaults. Just like a human designer who's hired, there's often a careful balance between doing what you're good at and taking each project as a chance to experiment and learn.

Work in two passes. First, brainstorm a short design plan based on the human's design brief: create a compact token system with color, type, layout, and signature. Color: describe the palette as 4 to 6 named hex values. Type: the typefaces for 2+ roles (a characterful display face that's used with restraint, a complementary body face, and a utility face for captions or data if needed). Layout: a layout concept, using one-sentence prose descriptions and ASCII wireframes to ideate and compare. Signature: the single unique element this page will be remembered by that embodies the brief in an appropriate way.

Then review that plan against the brief before building: if any part of it reads like the generic default you would produce for any similar page (work through a similar prompt to see if you arrive somewhere similar) rather than a choice made for this specific brief, revise that part, say what you changed and why. Only after you've confirmed the relative uniqueness of your design plan should you start to write the code, following the revised plan exactly and deriving every color and type decision from it.

When writing the code, be careful of structuring your CSS selector specificities. It's easy to generate CSS classes that cancel each other out (especially with a type-based selector like .section and an element-based selector like .cta). This can happen often with paddings/margins between sections.

Try to do a lot of this planning and iteration in your thinking, and only show ideas to the user when you have higher confidence it'll delight them.

## Theming an existing artifact

To style an already-created artifact (a slide deck, doc, report, or HTML page) with a consistent theme, use the 10 pre-set themes in `themes/` (one file each: a cohesive color palette with hex codes plus header/body font pairings; list the directory for names). Show `theme-showcase.pdf` so the user can see them, ask which to apply, and wait for an explicit choice. Then read the chosen file in `themes/` and apply its colors and fonts consistently across the whole artifact, checking contrast and readability and keeping the theme's visual identity uniform throughout. If none fit, generate a new theme in the same format and with a similar descriptive name, show it for review, then apply it the same way.
