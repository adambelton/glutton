module Identity
  class FrequentlyAskedQuestions < Shared::Base
    def view_template
      section(class: "marketing-faq", aria: { labelledby: "faq-heading" }) do
        h2(id: "faq-heading") { t("identity.entry.faq.title") }
        t("identity.entry.faq.questions").each do |question|
          details do
            summary { question.fetch(:question) }
            div(class: "marketing-faq-answer") do
              question.fetch(:answer).each { |paragraph| p { paragraph } }
            end
          end
        end
      end
    end
  end
end
