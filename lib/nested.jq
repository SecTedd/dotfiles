# lib/nested.jq: the nested macOS preferences of macos.sh, as JSON. $live is this Mac's
# value (null when never written), $wanted a file in macos/. A file names only what this
# setup sets, and only that is compared and written: a dictionary's entries field by
# field, a list's items. Everything else on the Mac stays as it is.

# $wanted laid over $current: objects merge field by field, anything else (a number, a
# list of key codes) is replaced whole
def laid_over($current; $wanted):
  if ($current | type) == "object" and ($wanted | type) == "object" then $current * $wanted
  else $wanted end;

# The file's dictionary keys or list items that this Mac doesn't have as wanted
def unset($live; $wanted):
  if ($wanted | type) == "array" then
    $wanted - ($live // [])
  else
    ($live // {}) as $current
    | [$wanted | keys[] | select(laid_over($current[.]; $wanted[.]) != $current[.])]
  end;

# unset() for a message, empty when the Mac has everything
def unset_text($live; $wanted):
  unset($live; $wanted) as $missing
  | if ($missing | length) == 0 then ""
    elif ($wanted | type) == "array" then "\($missing | length) list item(s)"
    else "entries \($missing | join(" "))"
    end;

# This Mac's value with the file applied
def merged($live; $wanted):
  if ($wanted | type) == "array" then ($live // []) + unset($live; $wanted)
  else laid_over($live // {}; $wanted) end;

# This Mac's values at the places $shape names (a dictionary down to its fields, a list
# whole); a place the Mac doesn't have keeps the value from $shape
def picked($live; $shape):
  if ($shape | type) == "object" and ($live | type) == "object" then
    reduce ($shape | keys[]) as $k ({};
      .[$k] = if $live | has($k) then picked($live[$k]; $shape[$k]) else $shape[$k] end)
  elif $live == null then $shape
  else $live end;

# What --save writes: the file's places read off this Mac, plus the dictionary entries
# $ids whole (a list is saved whole)
def saved($live; $wanted; $ids):
  if ($live | type) == "object" then
    picked($live; $wanted // {}) + ($live | with_entries(select(.key | IN($ids[]))))
  else
    $live
  end;

# The entries of $ids that this Mac's dictionary doesn't have, for a message
def unknown($live; $ids):
  if ($live | type) == "object" then
    [$ids[] | . as $id | select($live | has($id) | not)] | join(" ")
  else "" end;
