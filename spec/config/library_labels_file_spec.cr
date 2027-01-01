require "spec"
require "beryl"

# library_labels_spec.cr is the same file in every app. A change to it is made in
# every app, with the new SHA-256 here; this app's own facts stand in
# libraries_without_commit.yml.
describe "library_labels_spec.cr" do
  it "is the shared file, byte for byte" do
    Beryl::Crypto::V1::SHA256.digest(File.read("spec/config/library_labels_spec.cr").to_slice).hexstring.should eq(
      "067ab1294117807f0401b935e79c68c94d95ff293b5d962a8e9a69c554f14b15")
  end
end
