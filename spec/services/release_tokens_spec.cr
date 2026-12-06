require "../spec_helper"

describe ReleaseTokens do
  it "resolves each token field from the release index" do
    index = spec_release_index

    ReleaseTokens.resolve("Install {{release:amber_cli}} for Amber {{release:amber}}.", index).should eq("Install 2.0.21 for Amber 2.0.0-beta.18.")
    ReleaseTokens.resolve("{{release:amber.tag}} {{release:amber.date}}", index).should eq("v2.0.0-beta.18 December 4, 2026")
    ReleaseTokens.resolve("{{release:amber.url}}", index).should eq("https://github.com/amberframework/amber/releases/tag/v2.0.0-beta.18")
    ReleaseTokens.resolve("{{release:minecart.stable}}", index).should eq("2025.11.25.10")
  end

  it "leaves an unknown key or field as written and reports it" do
    index = spec_release_index
    text = "{{release:ambr}} {{release:amber.colour}} {{release:grant}}"

    ReleaseTokens.resolve(text, index).should eq(text)
    ReleaseTokens.list_of_unresolved_tokens(text, index).should eq(["{{release:ambr}}", "{{release:amber.colour}}", "{{release:grant}}"])
  end

  it "resolves tokens in rendered Markdown, including code samples" do
    current_cli = CurrentReleases.current["amber_cli"].version
    html = MarkdownPreprocessor.render("CLI {{release:amber_cli}}\n\n```bash\namber --version # {{release:amber_cli}}\n```\n")

    html.should contain("CLI #{current_cli}")
    html.should contain("amber --version # #{current_cli}")
    html.should_not contain("{{release:")
  end

  it "resolves tokens when the blog renders Markdown without preprocessing" do
    current_amber = CurrentReleases.current["amber"].version

    MarkdownPreprocessor.render("Amber {{release:amber}}", preprocess: false).should contain("Amber #{current_amber}")
  end

  it "resolves tokens in a docs page's title, description and body" do
    page = DocPage.from_yaml(%(title: "Install {{release:amber}}"\ndescription: "CLI {{release:amber_cli}}"))
    page.content = "Body {{release:amber}}"
    index = CurrentReleases.current

    page.title.should eq("Install #{index["amber"].version}")
    page.description.should eq("CLI #{index["amber_cli"].version}")
    page.content.should eq("Body #{index["amber"].version}")
  end
end
