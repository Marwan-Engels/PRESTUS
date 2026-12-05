function nifti_combine_seq(parameters, options, all_affixes)
% NIFTI_COMBINE_SEQ Sum and average simulation NIfTI outputs across sequential configs.
%
% For a set of sequential simulation runs (e.g. multiple stimulation targets
% or positions within one session), this function locates the individual
% NIfTI output files associated with each affix in ALL_AFFIXES, and — separately
% for each simulation space (T1w, MNI) and each metric type (intensity, MI,
% pressure, heating, heating_end, heatrise, heatrise_end) — combines them into:
%
%   1. A summed NIfTI ('*_combined_sum_*.nii.gz'), created by voxel-wise
%      addition (fslmaths -add) of all matching files across affixes.
%   2. A mean NIfTI ('*_combined_mean_*.nii.gz'), created by dividing the
%      summed image by the number of files that went into the sum.
%
% Files are matched using a combination of affix, simulation space tag, and
% file-type tag found in the filename. Metric types and simulation spaces
% are combined independently, so e.g. intensity files are never summed
% with heating files, and T1w files are never summed with MNI files.
%
% Combination/averaging is skipped (with a message) for any affix/space/
% type combination where fewer than 2 matching files are found, since
% there is nothing meaningful to sum or average in that case.
%
% Output files are written to a 'sequential_combined' subfolder inside
% parameters.io.dir_output.
%
% INPUTS:
%   parameters   - struct with at least parameters.io.dir_output and
%                  parameters.subject_id, used to locate input files and
%                  construct output filenames.
%   options      - struct, currently unused within this function but kept
%                  for interface consistency with related pipeline functions.
%   all_affixes  - cell array of affix strings (e.g. output_affix values
%                  from sequential configs) used to identify which files
%                  belong to this combination.
%
% OUTPUT:
%   parameters   - unmodified; returned for interface consistency.
%
% Example:
%   parameters = nifti_combine_seq(parameters, options, all_affixes);

    SUBID = num2str(parameters.subject_id);
    sim_spaces = {'T1w', 'MNI'};
    sim_types = {'intensity', 'MI', 'pressure', 'heating', 'heating_end', 'heatrise', 'heatrise_end'};

    % Get list of all nifti files
    filenames_nii  = dir(fullfile(parameters.io.dir_output, '*.nii.gz'));
    all_files = [fullfile(parameters.io.dir_output,{filenames_nii.name})];

    % Combine per specific metric the nifti files
    % First sum, then finally create average

    for i = 1:numel(sim_spaces)
        sim_space = sim_spaces{i};

        for j = 1:numel(sim_types)
            sim_type = sim_types{j};
            nii_files = {};

            % Build a regex that matches sim_type only at a boundary,
            % excluding cases where it's actually a longer type in the
            % list (e.g. 'heating' should not match 'heating_end').
            esc = regexptranslate('escape', sim_type);
            other_types = sim_types(~strcmp(sim_types, sim_type));
            extensions  = other_types(startsWith(other_types, [sim_type '_']));
            
            if ~isempty(extensions)
                suffixes = cellfun(@(x) x(length(sim_type)+1:end), extensions, 'UniformOutput', false);
                lookahead = ['(?!' strjoin(regexptranslate('escape', suffixes), '|') ')'];
            else
                lookahead = '';
            end
            
            % Boundary can be underscore, period, or start/end of string
            type_pattern = ['(^|[_.])' esc lookahead '($|[_.])'];

            for a = 1:numel(all_affixes)
                
                affix = all_affixes{a};
            
                % Find all files matching this affix + other fixed tags
                index_files = contains(all_files, affix) & ...
                            contains(all_files, sim_space) & ...
                            ~cellfun('isempty', regexp(all_files, type_pattern, 'once'));

                matched = all_files(index_files);
                nii_files = [nii_files, matched(:)'];
            end
            
            n_found = numel(nii_files);

            if n_found >= 2
                % Create output dir
                combined_subdir = fullfile(parameters.io.dir_output, 'sequential_combined');
                if ~exist(combined_subdir, 'dir'); mkdir(combined_subdir); end

                % Define output filename
                combined_out = fullfile(combined_subdir, ...
                ['sub-', SUBID,'_combined_SUM_', sim_space,'_', sim_type, '_', all_affixes{1}, '.nii.gz']);

                fprintf('Combining %d %s %s files\n', n_found, sim_space, sim_type);
                
                % Add recursively the nifti files
                add_str = '';
                for k = 2:n_found
                    add_str = [add_str, sprintf(' -add "%s"', nii_files{k})]; 
                end
                
                cmd = sprintf('fslmaths "%s"%s "%s"', nii_files{1}, add_str, combined_out);
                [status, result] = system(cmd);
                if status ~= 0
                    fprintf('\nERROR: FSLmaths command failed for %s %s: \n %s \n\n', sim_space, sim_type, result);
                else
                    % Average map: divide the combined sum by the number of files
                    mean_out = fullfile(combined_subdir, ...
                    ['sub-', SUBID,'_combined_AVERAGE_', sim_space,'_', sim_type, '_', all_affixes{1}, '.nii.gz']);
                    cmd_mean = sprintf('fslmaths "%s" -div %d "%s"', combined_out, n_found, mean_out);
                    [status_mean, result_mean] = system(cmd_mean);
                    if status_mean ~= 0
                        fprintf('\nERROR: FSLmaths command failed while computing %s %s mean: \n %s \n\n', sim_space, sim_type, result_mean);
                    end
                end
            elseif n_found == 1
                fprintf('Only 1 %s %s file found — skipping combination\n', sim_space, sim_type);
            else
                fprintf('No %s %s files found\n', sim_space, sim_type);
            end
        end
    end
end



