# Document drag

When a drag uses a system icon, its card shows the document's tab icon and name at full opacity. The card has its own
background, border and rounded corners. A crop of the dock tab includes the strip above the tab and the line below it.
It also inherits any focus mark in that strip. Those pixels belong to the window and do not travel with the card.

Trame captures the card without waiting for the renderer. The card holds the pointer at the same relative place as the
original tab. The insertion preview still takes the original tab's width and uses the selected tab's face. Only the
source tab fades. The drag icon gives way after the destination draws the insertion preview.
