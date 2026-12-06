class_name ProjectLinks
extends Object
## Every address the game points a player at, in one place.
##
## The feedback panel opens a new issue, the updater reads the releases, and a
## repository that moves or is renamed should be one edit here rather than a
## search through every screen that ever offered a link. Nothing else in the
## game spells out a URL.
##
## It sits under `src/ui`, outside the content fingerprint: where the
## repository lives has nothing to do with the pit a server is running.

const REPOSITORY := "https://github.com/AnatomikPerq/ThePit-Ascension"
const NEW_ISSUE := REPOSITORY + "/issues/new"
const RELEASES := REPOSITORY + "/releases"
