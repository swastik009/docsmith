# frozen_string_literal: true

# One example per bug fixed in 0.2.1.
RSpec.describe "0.2.1 regressions" do
  let(:user) { create(:user) }
  let(:manual) do
    Class.new(ActiveRecord::Base) do
      self.table_name = "posts"
      def self.name = "Post"
      include Docsmith::Versionable
      docsmith_config { auto_save false }
    end
  end

  def elapse_debounce(record)
    Docsmith::Document.where(subject: record).update_all(last_versioned_at: 1.hour.ago)
  end

  def contents(record) = record.versions.reload.map(&:content)

  it "keeps saving after max_versions starts pruning" do
    manual.docsmith_config { max_versions 2 }
    post = manual.create!(body: "0")
    numbers = (1..5).map { |i| post.update!(body: "b#{i}"); post.save_version!(author: user).version_number }

    expect(numbers).to eq([1, 2, 3, 4, 5])
    expect(post.versions.reload.map(&:version_number)).to eq([4, 5])
  end

  it "does not persist a version it refuses for max_versions" do
    manual.docsmith_config { max_versions 1 }
    post = manual.create!(body: "a")
    post.save_version!(author: user)
    post.tag_version!(1, name: "keep", author: user)
    post.update!(body: "b")

    expect { post.save_version!(author: user) }.to raise_error(Docsmith::MaxVersionsExceeded)
    expect(contents(post)).to eq(["a"])
  end

  it "prunes on restore too" do
    manual.docsmith_config { max_versions 2 }
    post = manual.create!(body: "a")
    post.save_version!(author: user)
    post.update!(body: "b")
    post.save_version!(author: user)
    post.restore_version!(1, author: user)

    expect(post.versions.reload.map(&:version_number)).to eq([2, 3])
  end

  it "lets the host record save with an empty body, and versions a later clearing" do
    expect(Post.create!(body: "").versions).to be_empty
    expect(Post.create!(body: nil).versions).to be_empty

    post = Post.create!(body: "a")
    elapse_debounce(post)
    post.update!(body: "")
    expect(contents(post)).to eq(["a", ""])
  end

  it "records author and summary when auto-save already captured the content" do
    post    = Post.create!(body: "a")
    version = post.save_version!(author: user, summary: "First draft")

    expect(version).to have_attributes(author: user, change_summary: "First draft", content: "a")
    expect(post.save_version!(author: user)).to be_nil
  end

  it "versions the last debounced edit before it is overwritten" do
    post = Post.create!(body: "a")
    post.update!(body: "b")
    post.update!(body: "final")
    elapse_debounce(post)
    post.update!(body: "next day")

    expect(contents(post)).to eq(["a", "final", "next day"])
  end

  it "versions a debounced edit before a restore discards it" do
    post = Post.create!(body: "a")
    post.update!(body: "final")
    post.restore_version!(1, author: user)

    expect(contents(post)).to eq(%w[a final a])
  end

  it "numbers versions correctly from stale instances" do
    post = manual.create!(body: "a")
    post.save_version!(author: user)
    one, two = Array.new(2) { manual.find(post.id).tap(&:current_version) }
    one.update!(body: "b")
    two.update!(body: "c")

    expect([one, two].map { |p| p.save_version!(author: user).version_number }).to eq([2, 3])
  end

  it "restores fields that are not columns (Action Text)" do
    klass = Class.new(manual) do
      attr_accessor :rich
      docsmith_config { auto_save true; debounce 0; content_field :rich; content_extractor ->(r) { "<div>#{r.rich}</div>" } }
    end
    post = klass.create!(rich: "1")
    post.update!(rich: "2", updated_at: 1.minute.from_now)
    post.restore_version!(1, author: user)

    expect(post.rich).to eq("<div>1</div>")
    expect(post.versions.reload.map(&:version_number)).to eq([1, 2, 3])
  end

  it "migrates replies once, and picks up later replies on a re-run" do
    post = manual.create!(body: "a b")
    post.save_version!(author: user)
    parent = post.add_comment!(version: 1, body: "q", author: user)
    post.add_comment!(version: 1, body: "r1", author: user, parent: parent)
    post.update!(body: "a c")
    post.save_version!(author: user)

    post.migrate_comments!(from: 1, to: 2)
    post.add_comment!(version: 1, body: "r2", author: user, parent: parent)
    post.migrate_comments!(from: 1, to: 2)

    expect(post.comments_on(version: 2).map { |c| [c.body, c.parent&.body] })
      .to contain_exactly(["q", nil], %w[r1 q], %w[r2 q])
  end

  it "re-anchors to the same occurrence of a repeated word" do
    post = manual.create!(body: "x total y total")
    post.save_version!(author: user)
    post.add_comment!(version: 1, body: "q", author: user, anchor: { start_offset: 10, end_offset: 15 })
    post.update!(body: "new total x total y total")
    post.save_version!(author: user)
    post.migrate_comments!(from: 1, to: 2)

    expect(post.comments_on(version: 2).first.anchor_data).to include("start_offset" => 20, "end_offset" => 25)
  end

  describe "diff to_html" do
    def html(from, to, type = :markdown)
      manual.docsmith_config { content_type type }
      post = manual.create!(body: from)
      post.save_version!(author: user)
      post.update!(body: to)
      post.save_version!(author: user)
      post.diff_from(1).to_html.gsub(/ class="[^"]+"/, "")
    end

    it "shows unchanged text, escaped" do
      expect(html("a <b> one z", "a <b> two z")).to eq("<div>a &lt;b&gt; <del>one</del><ins>two</ins> z</div>")
    end

    it "keeps the whitespace around deletions" do
      expect(html("a big dog", "a dog")).to eq("<div>a <del>big</del> dog</div>")
      expect(html("a b", "a")).to eq("<div>a <del>b</del></div>")
      expect(html("[\n1,\n2\n]", "[\n2\n]", :json)).to eq("<div>[\n<del>1,</del>\n2\n]</div>")
    end

    it "still supports custom renderers taking only the edits" do
      renderer = Class.new { def render_html(edits) = "#{edits.size} edits" }
      Docsmith.configure { |c| c.register_diff_renderer(:markdown, renderer) }
      expect(html("a", "b")).to eq("1 edits")
    ensure
      Docsmith::Diff::Renderers::Registry.reset!
    end
  end

  it "accepts table_prefix= from old initializers, with a warning" do
    expect { Docsmith.configure { |c| c.table_prefix = "x" } }.to output(/no effect/).to_stderr
  end

  it "refuses to change a saved version, except its summary and metadata" do
    version = create(:document_version)
    expect { version.update!(content: "tampered") }.to raise_error(ActiveRecord::ReadOnlyRecord)
    expect(version.reload.update!(change_summary: "note", metadata: { "k" => 1 })).to be(true)
  end

  it "removes history with the record, but not on soft delete" do
    post = Post.create!(body: "a")
    post.add_comment!(version: 1, body: "q", author: user)
    soft = Post.create!(body: "b")
    soft.define_singleton_method(:destroy) { run_callbacks(:destroy) { self } }

    [post, soft].each(&:destroy)
    expect(Docsmith::Document.all.map(&:subject)).to eq([soft])
    expect(Docsmith::DocumentVersion.pluck(:content)).to eq(["b"])
    expect(Docsmith::Comments::Comment.count).to eq(0)
  end

  it "creates documents from records with the configured content type" do
    manual.docsmith_config { content_type :html }
    post = manual.create!(body: "<p>a</p>")
    expect(Docsmith::Document.from_record(post).content_type).to eq("html")
    expect(post.save_version!(author: user).content_type).to eq("html")

    # Not Versionable: falls back to the global default
    Docsmith.configure { |c| c.default_content_type = :json }
    expect(Docsmith::Document.from_record(user).content_type).to eq("json")
  end

  it "does not share history between a record and its dup" do
    post = Post.create!(body: "a")
    copy = post.dup.tap(&:save!)
    expect(copy.versions.first.document).not_to eq(post.versions.first.document)
  end

  it "serializes concurrent first saves", :no_transaction do
    skip "in-memory SQLite is one connection" if ActiveRecord::Base.connection.adapter_name == "SQLite"

    id = manual.create!(body: "a").id
    Array.new(4) do |i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          post = manual.find(id)
          post.body = "t#{i}"
          post.save_version!(author: nil)
        end
      end
    end.each(&:join)

    expect(Docsmith::Document.where(subject_id: id).count).to eq(1)
    expect(manual.find(id).versions.map(&:version_number)).to eq([1, 2, 3, 4])
  ensure
    manual.find(id).destroy if id
  end
end
