module Foundation
  class PostDeployRun < ApplicationRecord
    def check_once!
      with_lock do
        return false if checked_at.present?

        work_counts = yield
        update!(**work_counts, checked_at: Time.current)
        true
      end
    end
  end
end
