module Identity
  class PrivacyNotice
    VERSIONS = %w[1 2].freeze
    CURRENT_VERSION = VERSIONS.last

    attr_reader :version

    def initialize(version:)
      @version = version
    end

    def self.current
      new(version: CURRENT_VERSION)
    end

    def translation_scope
      "identity.privacy_notice_v#{version}"
    end
  end
end
