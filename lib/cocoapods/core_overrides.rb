require 'cocoapods/sources_manager'

module Pod
  class Specification
    # @return [Boolean] Whether the specification ships only prebuilt artifacts
    #         (e.g. a Pod served from a binary cache). Such Pods are not
    #         expected to contain files declared by the podspec, such as a
    #         license file.
    #
    def prebuilt?
      specs = [root, *root.recursive_subspecs]
      artifact_attributes = %w[vendored_frameworks vendored_libraries resource_bundles resources]
      has_artifacts = specs.any? do |spec|
        artifact_attributes.any? { |attribute| spec.attributes_hash[attribute] }
      end
      specs.none? { |spec| spec.attributes_hash['source_files'] } && has_artifacts
    end
  end
end
