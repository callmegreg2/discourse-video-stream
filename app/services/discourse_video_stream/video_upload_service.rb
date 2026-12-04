# frozen_string_literal: true

require "base64"
require "erb"
require "openssl"

module DiscourseVideoStream
  class VideoUploadService
    include ::Service::Base

    CF_API_PATH =
      "https://api.cloudflare.com/client/v4/accounts/%{account_id}/stream?direct_user=true"
    BUNNY_API_HOST = "https://video.bunnycdn.com"
    DEFAULT_MAX_DURATION_SECONDS = 300
    DEFAULT_TUS_VERSION = "1.0.0"
    ALLOWED_CLIENT_METADATA_KEYS = %w[name filename filetype].freeze

    # @!method self.call(upload_length:, upload_metadata:, upload_defer_length:, tus_resumable:, creator_id:)
    #   @return [Service::Base::Context]

    params do
      attribute :upload_length, :string
      attribute :upload_metadata, :string
      attribute :upload_defer_length, :string
      attribute :tus_resumable, :string, default: DEFAULT_TUS_VERSION
      attribute :creator_id, :integer

      validate :length_valid_and_not_deferred

      private

      def length_valid_and_not_deferred
        if upload_defer_length.present?
          errors.add(:upload_length, :invalid)
        elsif upload_length.blank?
          errors.add(:upload_length, :blank)
        end
      end
    end

    model :upload_details

    FARADAY_TIMEOUT = 15
    FARADAY_OPEN_TIMEOUT = 5

    private

    def fetch_upload_details(params:)
      provider = SiteSetting.video_stream_provider.presence || "cloudflare"

      if provider == "bunny"
        fetch_bunny_upload_details(params)
      else
        fetch_cloudflare_upload_details(params)
      end
    end

    def fetch_cloudflare_upload_details(params)
      account_id = SiteSetting.video_stream_account_id.to_s.strip.presence
      api_token = SiteSetting.video_stream_api_token.to_s.strip.presence

      if account_id.blank? || api_token.blank?
        context.fail!(error: I18n.t("video_stream.errors.misconfigured"), status: 422)
      end

      validate_tus_upload!(params)

      response =
        Faraday.post(
          CF_API_PATH % { account_id: ERB::Util.url_encode(account_id) },
          nil,
          request_headers(api_token, params),
        ) do |req|
          req.options.timeout = FARADAY_TIMEOUT
          req.options.open_timeout = FARADAY_OPEN_TIMEOUT
        end

      if response.status >= 400
        log_failure(response.status, parse_body(response.body))
        context.fail!(error: I18n.t("video_stream.errors.upload_url"), status: 422)
      end

      upload_url = response.headers["Location"].presence

      if upload_url.blank?
        log_failure(response.status, parse_body(response.body))
        context.fail!(error: I18n.t("video_stream.errors.upload_url"), status: 422)
      end

      stream_media_id = response.headers["stream-media-id"]
      DeletedVideoTracker.record_upload(video_id: stream_media_id, provider: "cloudflare")

      {
        upload_url: upload_url,
        stream_media_id: stream_media_id,
        tus_resumable: response.headers["tus-resumable"].presence || sanitize_tus_version(params.tus_resumable),
      }
    rescue JSON::ParserError, Faraday::Error => error
      log_exception(error)
      context.fail!(error: I18n.t("video_stream.errors.upload_url"), status: 422)
    end

    def fetch_bunny_upload_details(params)
      library_id = SiteSetting.video_stream_bunny_library_id.to_s.strip.presence
      api_key = SiteSetting.video_stream_bunny_api_key.to_s.strip.presence

      if library_id.blank? || api_key.blank?
        context.fail!(error: I18n.t("video_stream.errors.misconfigured"), status: 422)
      end

      validate_tus_upload!(params)

      metadata = parse_metadata(params.upload_metadata)
      title = extract_video_title(metadata)

      create_response =
        Faraday.post(
          "#{BUNNY_API_HOST}/library/#{ERB::Util.url_encode(library_id)}/videos",
          { title: title }.to_json,
          {
            "AccessKey" => api_key,
            "Content-Type" => "application/json",
            "Accept" => "application/json",
          },
        ) do |req|
          req.options.timeout = FARADAY_TIMEOUT
          req.options.open_timeout = FARADAY_OPEN_TIMEOUT
        end

      if create_response.status >= 400
        log_failure(create_response.status, parse_body(create_response.body))
        context.fail!(error: I18n.t("video_stream.errors.upload_url"), status: 422)
      end

      body = parse_body(create_response.body)
      video_id = body["guid"].presence

      if video_id.blank?
        log_failure(create_response.status, body)
        context.fail!(error: I18n.t("video_stream.errors.upload_url"), status: 422)
      end

      expires = (Time.now + 24.hours).to_i
      signature_data = "#{library_id}#{api_key}#{expires}#{video_id}"
      signature = OpenSSL::Digest::SHA256.hexdigest(signature_data)

      DeletedVideoTracker.record_upload(video_id: video_id, provider: "bunny")

      {
        upload_url: "#{BUNNY_API_HOST}/tusupload",
        stream_media_id: video_id,
        tus_resumable: sanitize_tus_version(params.tus_resumable),
        extra_headers: {
          "AuthorizationSignature" => signature,
          "AuthorizationExpire" => expires.to_s,
          "LibraryId" => library_id.to_s,
          "VideoId" => video_id,
        },
      }
    rescue JSON::ParserError, Faraday::Error => error
      log_exception(error)
      context.fail!(error: I18n.t("video_stream.errors.upload_url"), status: 422)
    end

    def validate_tus_upload!(params)
      size_error = UploadValidator.validate_size(params.upload_length)
      context.fail!(error: size_error, status: 422) if size_error.present?

      metadata = parse_metadata(params.upload_metadata)
      decoded_filename = decode_metadata_value(metadata["name"] || metadata["filename"])
      ext_error = UploadValidator.validate_extension(decoded_filename, required: false)
      context.fail!(error: ext_error, status: 422) if ext_error.present?

      decoded_filetype = decode_metadata_value(metadata["filetype"])
      type_error = UploadValidator.validate_content_type(decoded_filetype)
      context.fail!(error: type_error, status: 422) if type_error.present?
    end

    def decode_metadata_value(encoded)
      return nil if encoded.blank?

      Base64.strict_decode64(encoded).to_s.gsub(/[\x00-\x1f]/, "").strip
    rescue ArgumentError
      encoded.to_s.gsub(/[\x00-\x1f]/, "").strip
    end

    def sanitize_tus_version(version)
      v = version.to_s.strip
      v.match?(/\A[0-9.]+\z/) ? v : DEFAULT_TUS_VERSION
    end

    def extract_video_title(metadata)
      if SiteSetting.video_stream_keep_original_name
        encoded_name = metadata["name"] || metadata["filename"]
        if encoded_name.present?
          sanitized = decode_metadata_value(encoded_name)
          return sanitized.truncate(255) if sanitized.present?
        end
      end

      "Discourse Video - #{Time.now.strftime('%Y-%m-%d %H:%M:%S')}"
    end

    def request_headers(api_token, params)
      headers = {
        "Authorization" => "Bearer #{api_token}",
        "Tus-Resumable" => sanitize_tus_version(params.tus_resumable),
        "Upload-Metadata" => build_upload_metadata(params.upload_metadata),
        "Upload-Length" => params.upload_length.to_s.strip,
      }

      headers["Upload-Creator"] = params.creator_id.to_s if params.creator_id.present?

      headers
    end

    def build_upload_metadata(raw_metadata)
      parsed = parse_metadata(raw_metadata)
      metadata = parsed.slice(*ALLOWED_CLIENT_METADATA_KEYS)

      unless SiteSetting.video_stream_keep_original_name
        metadata.delete("name")
        metadata.delete("filename")
      end

      if SiteSetting.video_stream_keep_original_name && metadata.key?("filename") && !metadata.key?("name")
        metadata["name"] = metadata["filename"]
      end

      max_duration =
        [SiteSetting.video_stream_max_duration.to_i, 1].max if SiteSetting.video_stream_max_duration.present?
      max_duration ||= DEFAULT_MAX_DURATION_SECONDS
      # Always enforce server maxDurationSeconds; ignore any client-supplied override
      metadata["maxDurationSeconds"] = Base64.strict_encode64(max_duration.to_s)

      metadata.map { |key, value| value.present? ? "#{key} #{value}" : key }.join(",")
    end

    def parse_metadata(raw_metadata)
      return {} if raw_metadata.blank?

      raw_metadata
        .split(",")
        .each_with_object({}) do |pair, hash|
          key, value = pair.strip.split(" ", 2)
          next if key.blank?

          hash[key] = value
        end
    end

    def parse_body(raw_body)
      return {} if raw_body.blank?
      return raw_body if raw_body.is_a?(Hash) || raw_body.is_a?(Array)

      JSON.parse(raw_body)
    rescue JSON::ParserError
      { "raw" => raw_body.to_s.truncate(500) }
    end

    def log_failure(status, body)
      Rails.logger.error("[VideoStream] Failed to fetch upload URL (status=#{status}): #{body}")
    end

    def log_exception(error)
      Rails.logger.error("[VideoStream] Upload URL request raised #{error.class}: #{error.message}")
    end
  end
end
