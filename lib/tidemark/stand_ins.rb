# rbs_inline: enabled

module Tidemark
  # Responsibility: let a job's arguments load when the records they name are
  # not in this database. The check asks whether the record's class still
  # loads, not whether the row is there; a missing row is the job's own
  # business at run time.
  module StandIns
    module Locate
      # @rbs gid: untyped
      # @rbs options: Hash[Symbol, untyped]
      def locate(gid, options = {})
        super
      rescue ActiveRecord::RecordNotFound
        gid = GlobalID.parse(gid) unless gid.is_a?(GlobalID)
        gid.model_class.new(gid.model_class.primary_key => gid.model_id)
      end
    end

    # @rbs &block: () -> untyped
    # @rbs return: untyped
    def self.around(&block)
      GlobalID::Locator.singleton_class.prepend(Locate) unless GlobalID::Locator.singleton_class <= Locate
      block.call
    end
  end
end
