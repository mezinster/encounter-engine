require "rails_helper"

describe GameFileUpload do
  before(:each) do
    @game = create_game
    @user = create_user
  end

  def upload(name, claimed_type = "application/octet-stream")
    GameFileUpload.new(@game, fixture_upload(name, claimed_type), @user).call
  end

  # Decode, do not ask. Vips.get_suffixes.include?(".heic") is true whenever
  # the .heic loader module registers -- which happens with libheif1 alone,
  # independent of whether any HEVC decoder is installed. On this very host
  # that predicate returned TRUE while every pixel decode failed with a seek
  # 8 bytes past EOF, because libheif was present with only its AV1 plugins
  # and without libheif-plugin-libde265. HEIC is HEVC, not AV1.
  #
  # Registration is not capability. Ask the question you actually mean.
  def heic_capable?
    Vips::Image.new_from_file(heic_fixture_path).write_to_buffer(".jpg")
    true
  rescue Vips::Error
    false
  end

  def fixture_path(name)
    Rails.root.join("spec/fixtures/files", name).to_s
  end

  def heic_fixture_path
    fixture_path("photo.heic")
  end

  describe "accepting a photograph" do
    it "stores it, attached and persisted" do
      file = upload("photo.jpg")

      expect(file).to be_persisted
      expect(file.file).to be_attached
      expect(file.game).to eq(@game)
      expect(file.uploaded_by).to eq(@user)
    end

    it "records the sniffed content type, not the claimed one" do
      file = upload("photo.jpg", "application/pdf")

      expect(file.content_type).to eq("image/jpeg")
    end

    it "builds both variants eagerly, so reading never allocates disk" do
      file = upload("photo.jpg")

      expect(file.web_variant).to be_present
      expect(file.thumb_variant).to be_present

      # Not `be > 0`: that's trivially true and would not notice
      # derived_byte_size landing at any wrong positive number (it did, at
      # 2x the canonical byte_size, before the v.image.blob fix -- see the
      # "sets all four denormalised fields" example below). Pin the real
      # figure, read straight from the variants' own attached images.
      true_derived_size = [ file.web_variant, file.thumb_variant ].compact.sum { |v| v.image.blob.byte_size }
      expect(file.derived_byte_size).to eq(true_derived_size)
    end

    it "sets byte_size to the canonical bytes, not the upload" do
      file = upload("photo.jpg")

      expect(file.byte_size).to eq(file.file.byte_size)
      # Both sides above read the same blob, so that assertion alone holds for
      # any value whatsoever -- including the uploaded size, which is the thing
      # the example is named after and never mentioned. Name it.
      expect(file.byte_size).not_to eq(File.size(fixture_path("photo.jpg")))
    end
  end

  # The read-only counterparts FileDeliveriesController uses (design invariant
  # I1: serving an existing file and its variants is a pure read). Unlike
  # web_variant/thumb_variant, these must never generate a variant record --
  # only resolve one that already exists.
  describe "existing_web_variant / existing_thumb_variant" do
    it "resolve the same variant records web_variant/thumb_variant already generated at upload" do
      file = upload("photo.jpg")

      expect(file.existing_web_variant.blob).to eq(file.web_variant.image.blob)
      expect(file.existing_thumb_variant.blob).to eq(file.thumb_variant.image.blob)
    end

    it "return nil, and create no record, when the variant record has been wiped" do
      file = upload("photo.jpg")
      file.file.blob.variant_records.destroy_all

      expect {
        expect(file.existing_web_variant).to be_nil
        expect(file.existing_thumb_variant).to be_nil
      }.not_to change { file.file.blob.variant_records.reload.count }.from(0)
    end
  end

  # Active Storage calls Vips.block_untrusted(true) when it loads ruby-vips at
  # boot (activestorage's lib/active_storage/vips.rb, since Rails 8.1.4.1), and
  # image_processing >= 2.0 makes the same call when it loads. The setting is
  # process-wide, so it covers GameFileUpload's direct Vips calls too. Both
  # halves matter: the block is on, and it costs no accepted format.
  describe "libvips' unfuzzed loaders" do
    it "are refused from boot" do
      # Without the block, libvips hands these HTML bytes to magickload where
      # the ImageMagick module is installed (it is on a typical dev machine):
      # the error then names magick, not the format. Where the module is
      # absent the message is the same either way, so this example can only
      # fail on a machine that has it.
      expect {
        Vips::Image.new_from_file(fixture_path("not-really.jpg"), :access => :sequential)
      }.to raise_error(Vips::Error, /not a known file format/)
    end

    # HEIC is proven under the same block in the image itself, by the "Prove
    # libvips is in the image, with HEIC support" step of images.yml, which
    # requires image_processing/vips (and so sets the block) before decoding.
    %w[photo.jpg geotagged.jpg small.png animation.gif].each do |name|
      it "still decode #{name}" do
        image = Vips::Image.new_from_file(fixture_path(name), :access => :sequential)

        expect(image.write_to_buffer(".png").bytesize).to be > 0
      end
    end
  end

  describe "rejecting" do
    it "a file whose bytes are HTML however it is named" do
      file = upload("not-really.jpg", "image/jpeg")

      expect(file).not_to be_persisted
      expect(file.errors[:file]).not_to be_empty
    end

    it "a type the operator removed from allowed_extensions" do
      Setting.put("allowed_extensions", "png")

      file = upload("photo.jpg")

      expect(file).not_to be_persisted
    end

    # PERMITTED cannot currently reject anything, and that is worth being
    # precise about rather than papering over: MIME_TO_EXTENSION only ever
    # yields jpg/png/gif/heic/pdf, every one of which is already in PERMITTED,
    # so the `& PERMITTED` intersection is unreachable by construction. An
    # end-to-end test is therefore impossible -- an SVG never maps to an
    # extension at all, so it is rejected as unsupported_type and never reaches
    # the intersection. A test asserting otherwise would pass for the wrong
    # reason.
    #
    # PERMITTED still earns its place as a ceiling against a FUTURE edit adding
    # an unsafe mapping. So pin exactly that: the invariant, not the constant.
    it "never maps a MIME type to an extension outside PERMITTED" do
      mapped = GameFileUpload::MIME_TO_EXTENSION.values.uniq

      expect(mapped - GameFile::PERMITTED).to be_empty
    end

    it "a file larger than file_max_megabytes" do
      Setting.put("file_max_megabytes", 0)

      file = upload("photo.jpg")

      expect(file).not_to be_persisted
      expect(file.errors[:file]).not_to be_empty
    end

    # file_max_megabytes bounds the COMPRESSED bytes and says nothing about
    # what they decode to. This one is small enough to sail past every byte
    # check and still costs 64 megapixels of libvips work -- in the request,
    # because the queue adapter is :inline.
    it "an image that is small on disk and enormous once decoded" do
      path = Rails.root.join("tmp", "pixel-bomb-#{Process.pid}.png")

      begin
        Vips::Image.black(8000, 8000).write_to_file(path.to_s)

        expect(File.size(path)).to be < Setting.integer("file_max_megabytes") * 1024 * 1024
        expect(8000 * 8000).to be > GameFileUpload::MAX_PIXELS

        file = GameFileUpload.new(
          @game, Rack::Test::UploadedFile.new(path, "image/png"), @user
        ).call

        expect(file).not_to be_persisted
        expect(file.errors[:file]).not_to be_empty
      ensure
        File.delete(path) if File.exist?(path)
      end
    end

    # The counterpart: an ordinary photograph is nowhere near the ceiling, so
    # "reject everything" cannot satisfy the example above.
    it "but not an ordinary photograph, which is far below the ceiling" do
      expect(upload("photo.jpg")).to be_persisted
    end

    # A PDF must never reach the pixel probe: answering it would mean invoking
    # vips' PDF loader on untrusted bytes, which the design refuses outright
    # (§2, "No PDF rasterisation").
    it "never asks libvips to decode a PDF in order to measure it" do
      expect(Vips::Image).not_to receive(:new_from_file)

      expect(upload("map.pdf")).to be_persisted
    end
  end

  describe "allowed_extensions spelling" do
    # Nothing ever maps to "jpeg": MIME_TO_EXTENSION sends image/jpeg to "jpg".
    # An operator narrowing the list to the spelling on the shipped default
    # must not thereby block every JPEG.
    it "treats jpeg and jpg as the same format" do
      Setting.put("allowed_extensions", "jpeg png")

      expect(upload("photo.jpg")).to be_persisted
    end

    it "still refuses a format the operator left out" do
      Setting.put("allowed_extensions", "jpeg png")

      expect(upload("map.pdf")).not_to be_persisted
    end
  end

  describe "the per-request batch ceiling" do
    # GameFileUpload ingests one file, so the count is only knowable one level
    # up -- phase 2B's controller. The check has to exist somewhere the caller
    # can reach, or max_files_per_upload is a setting the admin page offers and
    # no code obeys.
    it "answers for a count at and above max_files_per_upload" do
      Setting.put("max_files_per_upload", 3)

      expect(GameFileUpload.batch_within_limit?(3)).to be true
      expect(GameFileUpload.batch_within_limit?(4)).to be false
    end

    it "refuses with a translated message naming the operator's limit" do
      Setting.put("max_files_per_upload", 3)

      expect(GameFileUpload.batch_limit_message)
        .to eq("За один раз можно загрузить не больше 3 файлов")
    end
  end

  describe "canonicalisation" do
    it "strips EXIF, including the GPS that would give a location puzzle away" do
      file = upload("geotagged.jpg")

      file.file.open do |io|
        stored = Vips::Image.new_from_file(io.path)
        expect(stored.get_fields.grep(/GPS/)).to be_empty
      end
    end

    it "converts HEIC to JPEG and says so in the stored name" do
      unless heic_capable?
        # In CI this MUST fail. The shipped image is built with libheif and the
        # app-image job already proves it prints "libvips ok, HEIC ok", so
        # missing capability there means the Dockerfile regressed. Locally it is
        # a machine limitation, not a defect.
        raise "libvips has no HEIC support and this is CI" if ENV["CI"].present?

        skip "libvips here lacks HEIC support; CI covers this conversion"
      end

      file = upload("photo.heic")

      expect(file.content_type).to eq("image/jpeg")
      expect(file.filename).to end_with(".jpg")
    end

    it "leaves a PDF's bytes untouched and gives it no variants" do
      file = upload("map.pdf")

      expect(file.content_type).to eq("application/pdf")
      expect(file.web_variant).to be_nil
      expect(file.thumb_variant).to be_nil
      expect(file.derived_byte_size).to eq(0)
    end

    it "gives a GIF a thumb but leaves web as the original" do
      file = upload("animation.gif")

      expect(file.thumb_variant).to be_present
      expect(file.web_variant).to be_nil
    end
  end

  describe "a file whose pixels fail to decode only after the row is committed" do
    # canonicalise never runs a GIF through Vips -- it passes the raw io
    # straight through (see canonicalise). The first time libvips touches a
    # GIF's pixel data is thumb_variant's `.processed` call inside
    # measure_derived!, which runs AFTER @game.with_lock's transaction has
    # already committed the GameFile row. A GIF that sniffs correctly but
    # fails to decode therefore fails only once a persisted, quota-consuming
    # row already exists.
    it "sniffs as image/gif despite having no valid frame data" do
      mime = File.open(Rails.root.join("spec/fixtures/files/corrupt.gif"), "rb") do |io|
        Marcel::MimeType.for(io)
      end

      expect(mime).to eq("image/gif")
    end

    it "rejects the upload and leaves no row or blob behind" do
      games_before = GameFile.count
      blobs_before = ActiveStorage::Blob.count

      file = upload("corrupt.gif")

      expect(file).not_to be_persisted
      expect(file.errors[:file]).not_to be_empty
      expect(GameFile.count).to eq(games_before)
      expect(ActiveStorage::Blob.count).to eq(blobs_before)
    end

    # The counterpart: a GIF that actually decodes must still succeed, so
    # "reject every GIF" cannot satisfy the example above.
    it "still accepts a GIF that decodes cleanly" do
      file = upload("animation.gif")

      expect(file).to be_persisted
      expect(file.thumb_variant).to be_present
    end
  end

  describe "filename collisions" do
    it "suffixes rather than overwriting, because a game may be running" do
      first  = upload("photo.jpg")
      second = upload("photo.jpg")

      expect(second).to be_persisted
      expect(second.filename).not_to eq(first.filename)
      expect(second.filename).to eq("photo-2.jpg")
    end

    it "re-suffixes on retry against a row that appeared after the name was chosen" do
      # The model validation is TOCTOU-racy against its own unique index.
      # Simulate the loser of that race properly: the conflicting row must
      # appear AFTER unique_filename has already decided "photo.jpg" is free,
      # or the retry re-derives the same name and the re-suffix is never
      # exercised. Seeding it from inside the first unique_filename call puts it
      # in exactly the right window -- and outside the savepoint the failing
      # INSERT rolls back, so it survives to be seen by the retry.
      seeded = false
      allow_any_instance_of(GameFileUpload)
        .to receive(:unique_filename).and_wrap_original do |original, candidate|
        name = original.call(candidate)

        unless seeded
          seeded = true
          GameFile.new(:game => @game, :uploaded_by => @user, :filename => name,
                       :content_type => "image/jpeg", :byte_size => 1,
                       :derived_byte_size => 0).save(:validate => false)
        end

        name
      end

      raised = false
      allow_any_instance_of(GameFile).to receive(:save!).and_wrap_original do |original, *args|
        unless raised
          raised = true
          raise ActiveRecord::RecordNotUnique, "simulated"
        end

        original.call(*args)
      end

      file = upload("photo.jpg")

      expect(file).to be_persisted
      expect(file.filename).to eq("photo-2.jpg")
    end

    it "rejects rather than raising when the retry collides too" do
      # The design says retry once, then 422. Unrescued, a second collision is
      # a 500 for a duplicate name.
      allow_any_instance_of(GameFile)
        .to receive(:save!).and_raise(ActiveRecord::RecordNotUnique, "simulated")

      file = upload("photo.jpg")

      expect(file).not_to be_persisted
      expect(file.errors[:file]).not_to be_empty
    end

    # White-box, deliberately, because there is no black-box way to observe it
    # on this adapter. The save runs inside @game.with_lock's open transaction.
    # On PostgreSQL a unique violation aborts that whole transaction, so a
    # nested transaction with the default requires_new: false -- which joins the
    # outer one rather than opening a savepoint -- leaves the retry's INSERT
    # raising PG::InFailedSqlTransaction instead of succeeding. SQLite has no
    # aborted-transaction state and cannot demonstrate the failure, so without
    # this example the regression would be invisible until production.
    it "saves inside a real savepoint, which is what lets the retry run on PostgreSQL" do
      expect(GameFile).to receive(:transaction).with(:requires_new => true).and_call_original

      expect(upload("photo.jpg")).to be_persisted
    end
  end

  it "sets all four denormalised fields in one place" do
    file = upload("photo.jpg")

    expect(file.byte_size).to be > 0
    expect(file.content_type).to be_present
    expect(file.checksum).to be_present

    # Not `be > 0`: that passed even while derived_byte_size was landing at
    # 2x the canonical byte_size (VariantWithRecord#blob is the SOURCE blob,
    # not the derivative's own). Read the true figure straight from the
    # variants' own attached images -- v.image.blob, the same expression
    # measure_derived! now uses -- rather than hardcoding a number libvips
    # could change by a byte on the next encoder update.
    true_derived_size = [ file.web_variant, file.thumb_variant ].compact.sum { |v| v.image.blob.byte_size }
    expect(file.derived_byte_size).to eq(true_derived_size)
  end

  describe "disk protection" do
    it "refuses when the game is over its quota" do
      Setting.put("game_quota_megabytes", 0)

      file = upload("photo.jpg")

      expect(file).not_to be_persisted
      expect(file.errors[:file].join).to match(/\d/)   # the message carries numbers
    end

    it "refuses when the instance cap is reached" do
      Setting.put("instance_cap_megabytes", 0)

      expect(upload("photo.jpg")).not_to be_persisted
    end

    it "refuses when free space is below the floor" do
      allow(DiskSpace).to receive(:available_megabytes).and_return(10)
      Setting.put("free_space_floor_megabytes", 3072)

      file = upload("photo.jpg")

      expect(file).not_to be_persisted
    end

    it "allows when free space is above the floor" do
      allow(DiskSpace).to receive(:available_megabytes).and_return(9999)

      expect(upload("photo.jpg")).to be_persisted
    end

    it "counts variants against the quota, not just the canonical bytes" do
      first = upload("photo.jpg")

      expect(GameFile.storage_used_by(@game)).to eq(first.byte_size + first.derived_byte_size)
    end

    # The pre-check can only compare the UPLOADED size; what lands is
    # byte_size + web + thumb, and the derived bytes are always additional. So
    # arrange a game sitting exactly at the pre-check's limit: 1042447 + 6129
    # (photo.jpg's uploaded size) is exactly 1 MB, so the pre-check passes on
    # the nose -- and the variants then push the real total over.
    it "re-checks after measuring, because the pre-check cannot see the variants" do
      Setting.put("game_quota_megabytes", 1)
      create_game_file(:game => @game, :byte_size => 1042447, :derived_byte_size => 0)

      rows_before  = GameFile.count
      blobs_before = ActiveStorage::Blob.count

      file = upload("photo.jpg")

      expect(file).not_to be_persisted
      expect(file.errors[:file].join).to match(/\d/)      # the message carries numbers
      expect(GameFile.count).to eq(rows_before)           # the committed row is gone again
      expect(ActiveStorage::Blob.count).to eq(blobs_before)
    end

    it "keeps the file when the variants still fit" do
      Setting.put("game_quota_megabytes", 1)

      file = upload("photo.jpg")

      expect(file).to be_persisted

      # Not `be > 0` -- see the comment on the same pattern earlier in this file.
      true_derived_size = [ file.web_variant, file.thumb_variant ].compact.sum { |v| v.image.blob.byte_size }
      expect(file.derived_byte_size).to eq(true_derived_size)
    end

    # Rails.root and the storage service root are the same filesystem today and
    # are not the same directory -- and config/deploy.yml now mounts
    # /rails/storage as its own volume, with config/storage.yml recommending its
    # own partition. Probing the wrong one would read healthy forever.
    it "probes the filesystem uploads land on, not Rails.root" do
      FileUtils.mkdir_p(ActiveStorage::Blob.service.root)

      expect(ActiveStorage::Blob.service.root.to_s).not_to eq(Rails.root.to_s)
      expect(DiskSpace).to receive(:available_megabytes)
        .with(ActiveStorage::Blob.service.root.to_s).and_return(9999)

      expect(upload("photo.jpg")).to be_persisted
    end
  end
end
