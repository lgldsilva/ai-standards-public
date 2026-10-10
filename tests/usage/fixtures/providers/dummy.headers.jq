include "norm";
if .["x-dummy-remaining"] == null then empty
else { windows: [ window("5h"; .["x-dummy-remaining"]; .["x-dummy-reset"]) ] } end
