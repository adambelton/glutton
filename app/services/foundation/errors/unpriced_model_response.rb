module Foundation
  module Errors
    # Usage can be reliable when the response model cannot be priced.
    class UnpricedModelResponse < RubyLLM::Error
    end
  end
end
