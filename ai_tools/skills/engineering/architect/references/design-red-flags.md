# Design red flags

A red flag is a reason to revise or reject the shape.

## Information leakage

Information leakage makes multiple modules depend on the same internal decision.

Public re-exports of transport or wire types are leakage. Parse external data into domain types behind the interface. Keep storage schemas, framework objects, and protocol details private.

## Split ownership

More than one module writes the same state or keeps its own copy of it.

Give each piece of state one owner. Other modules read it or ask the owner to change it.

## Two ways to do one task

The design supports more than one way to do the same task.

Keep one way. Move callers off the others and delete them in the same change.

## Hand-synced list

Two or more places list the same items, and adding an item means editing every list.

Keep one list and derive the others from it. If a list can't be derived, make the build fail when the lists disagree.
