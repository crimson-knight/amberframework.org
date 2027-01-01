# Fails when shard.yml or shard.lock gives a library another version than the
# installed source has. Run it after `minecart install --frozen`.
require "./library_labels"

list_of_wrong_labels = LibraryLabels.wrong_labels_in(".")
list_of_wrong_labels.each { |line| STDERR.puts line }
exit list_of_wrong_labels.empty? ? 0 : 1
