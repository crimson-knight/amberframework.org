require "../spec_helper"

describe CurrentReleases do
  it "picks the newest release of each project by publication time" do
    index = spec_release_index

    index["amber"].version.should eq("2.0.0-beta.18")
    index["amber"].tag.should eq("v2.0.0-beta.18")
    index["amber"].url.should eq("https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.18")
    index["amber"].published_on.should eq("December 4, 2026")
    index["amber_cli"].version.should eq("2.0.21")
  end

  it "separates the newest stable release from a newer prerelease" do
    minecart = spec_release_index["minecart"]

    minecart.version.should eq("2025.11.25.11")
    minecart.stable_version.should eq("2025.11.25.10")
    minecart.newest_prerelease.try(&.tag_name).should eq("v2025.11.25.11")
  end

  it "has no stable version when every release is a prerelease" do
    spec_release_index["amber"].stable_version.should be_nil
  end

  it "builds the GitHub compare link from a written-for version in the project's tag form" do
    amber = spec_release_index["amber"]

    amber.compare_url("2.0.0-beta.10").should eq("https://github.com/amberframework/amber/compare/v2.0.0-beta.10...v2.0.0-beta.18")
    amber.current?("v2.0.0-beta.18").should be_true
    amber.current?("2.0.0-beta.17").should be_false
  end

  it "returns nil for a project without releases and raises a named error from the strict lookup" do
    index = spec_release_index

    index["grant"]?.should be_nil
    expect_raises(ReleaseIndex::MissingRelease, /grant/) { index["grant"] }
  end

  it "resolves every tracked project the checked-in catalog has releases for" do
    index = CurrentReleases.current

    {"amber", "amber_cli", "grant", "asset_pipeline", "minecart", "crystal_alpha", "micrate"}.each do |key|
      index[key]?.should_not be_nil
    end
  end
end
