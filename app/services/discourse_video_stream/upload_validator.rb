# frozen_string_literal: true

module DiscourseVideoStream
  module UploadValidator
    BYTES_IN_MEGABYTE = 1_000_000
    ALLOWED_CONTENT_TYPE_PREFIXES = %w[video/ application/octet-stream].freeze

    module_function

    def allowed_extensions
      SiteSetting
        .video_stream_allowed_extensions
        .to_s
        .split(",")
        .map { |ext| ext.strip.downcase }
        .reject(&:blank?)
    end

    def max_file_size_mb
      [SiteSetting.video_stream_max_file_size.to_i, 1].max
    end

    def max_file_size_bytes
      max_file_size_mb * BYTES_IN_MEGABYTE
    end

    def validate_size(raw_size)
      size_str = raw_size.to_s.strip
      unless size_str.match?(/\A\d+\z/)
        return I18n.t("video_stream.errors.invalid_file_size")
      end

      size_bytes = size_str.to_i
      if size_bytes <= 0
        return I18n.t("video_stream.errors.invalid_file_size")
      end

      if size_bytes > max_file_size_bytes
        return I18n.t("video_stream.errors.file_too_large", max_size_mb: max_file_size_mb)
      end

      nil
    end

    def validate_extension(file_name, required: false)
      extensions = allowed_extensions
      name = file_name.to_s.strip

      if name.blank?
        return required && extensions.any? ? I18n.t("video_stream.errors.invalid_extension", extensions: extensions.join(", ")) : nil
      end

      return nil if extensions.empty?

      ext = File.extname(name).delete_prefix(".").downcase
      unless ext.present? && extensions.include?(ext)
        return I18n.t("video_stream.errors.invalid_extension", extensions: extensions.join(", "))
      end

      nil
    end

    def validate_content_type(content_type)
      normalized = content_type.to_s.strip.downcase
      return nil if normalized.blank?

      return nil if ALLOWED_CONTENT_TYPE_PREFIXES.any? { |prefix| normalized.start_with?(prefix) }

      I18n.t("video_stream.errors.invalid_file_type")
    end
  end
end
