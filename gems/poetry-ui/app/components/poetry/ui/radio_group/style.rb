# frozen_string_literal: true

module Poetry
  module Ui
    module RadioGroup
      # Style dictionary for the RadioGroup family: the well + dot
      # treatments ride the themes. The indicator is a theme-SIZED box so
      # the absolutely-centered dot anchors against a real rect regardless
      # of the item's display - an unsized anchor span centers only by
      # flow accident (7px off under nova's flex item). :input stays the
      # hidden native form bridge, :row the label pairing row and
      # :row_described the row of an item with a description - all
      # structural, no cn names. The description itself wears the Field
      # family's cn-field-description, so the themes size and colour it.
      class Style < Poetry::Core::Style
        base "cn-radio-group w-full"

        element :item, "cn-radio-group-item group/radio-group-item peer relative aspect-square " \
                       "shrink-0 border outline-none after:absolute after:-inset-x-3 " \
                       "after:-inset-y-2 disabled:cursor-not-allowed disabled:opacity-50"

        element :indicator, "cn-radio-group-indicator"

        # The checked dot - a bare themed span (bg + size + centering all
        # live in the theme's cn-radio-group-indicator-icon rule).
        element :dot, "cn-radio-group-indicator-icon"

        # The form participant: one hidden native radio PER item, shared
        # name - out of the Tab order and the accessibility tree (the
        # role=radio button is the accessible control).
        element :input, "sr-only"

        # The item+Label pairing row (radio-group-demo parity) rendered
        # when an item passes label:.
        element :row, "flex items-center gap-3"

        # The row of an item with a description (description: outside the
        # card form): the Field's horizontal grid in small. The dot and the
        # label share the first line, centred on each other at any theme's
        # type size, and the description sits under the label in the second
        # column. The hidden radio is placed absolutely and takes no cell.
        # minmax(0,1fr) lets a long unbroken word wrap inside the row.
        element :row_described, "grid grid-cols-[auto_minmax(0,1fr)] items-center gap-x-3 gap-y-1"

        # The description line of a plain item, under the label: the Field
        # family's theme hook. It keeps its strength beside a disabled
        # radio, as a Field's hint does beside a disabled control: muted
        # text at half strength no longer holds 4.5:1, and the line under
        # an option nobody can choose is where a form says why.
        element :item_description, "cn-field-description col-start-2"

        # The choice-card row (item variant: :card): the card IS the
        # label, wearing the Field family's cn-field-label hooks so one
        # theme rule styles choice cards wherever they appear. Upstream
        # nests FieldLabel > Field > FieldContent; poetry flattens the
        # row onto the label (cn-field-label-card carries the border/
        # padding the nested [data-slot=field] selectors keyed upstream).
        # cn-label rides along because the card is a plain <label>, not
        # the Label component (part-ownership: a nested data-component
        # boundary would hand the card slots to Label).
        element :card, "cn-label cn-field-label cn-field-label-card flex w-full items-center " \
                       "select-none has-data-disabled:opacity-50"
        element :card_content, "cn-field-content group/field-content flex flex-1 flex-col " \
                               "leading-snug"
        element :card_title, "cn-field-title flex w-fit items-center"
        element :card_description, "cn-field-description"
      end
    end
  end
end
