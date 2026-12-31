function [result, telemetry] = predictVtch(ecg_data1,ecg_data2,Fs)

    model = load(cinc2015_logic_ml_model_path('vtchPredictive_Model.mat'), ...
        'svm_struct', 'mean_x', 'max_x', 'min_x');
    svm_struct = model.svm_struct;
    mean_x = model.mean_x;
    max_x = model.max_x;
    min_x = model.min_x;

    pred_result = [0 0];
    test_s = 1;
    telemetry = empty_predict_vtch_telemetry();

    for loop=1:1:2
        lead_telemetry = empty_lead_telemetry(loop);

        if(loop == 1)
            ecg_data = ecg_data1;
        else
            ecg_data = ecg_data2;
        end

        [x_fv,tn,ecg_data1] = get_fv2(ecg_data,Fs);

        [num_seg,~] = size(x_fv);
        lead_telemetry.num_segments = num_seg;
        lead_telemetry.flat_flag = logical(tn ~= 0);

        flat = 0;

        if(tn==0)

            test_set = x_fv;

            [m_test,n_test] = size(test_set);
            test_f = m_test;
        else
            flat = 1;
        end

        if(~flat)
            test_len = test_f - test_s + 1;

            for i=1:1:n_test
                test_set(:,i) = (test_set(:,i) - mean_x(i))/(max_x(i) - min_x(i));
            end

            test_x = [ones(test_len,1) test_set];

            [svm_y,predict_score] = predict(svm_struct,test_x);
            pos = find(svm_y == 1);
            lead_telemetry.svm_labels = svm_y(:).';
            lead_telemetry.svm_score_column1 = predict_score(:,1).';
            lead_telemetry.positive_window_indices = pos(:).';

            vhconf_val = find(predict_score(pos,1) < -1.1);
            lead_telemetry.high_confidence_positive_indices = pos(vhconf_val).';
            lead_telemetry.high_confidence_ratio = length(vhconf_val) / max(1, num_seg);

            rlocs = get_rpeaks(ecg_data1,Fs);
            ecg_block = ecg_data1;
            lead_telemetry.r_peak_indices = rlocs(:).';
            if isempty(rlocs)
                rval = zeros(1, 0);
                rzero_len = zeros(1, 0);
                rzero_ind = zeros(1, 0);
            else
                max_ecgblock = max(ecg_block(rlocs));
                ecg_block_pos = find(ecg_block >= 0);
                ecg_block(ecg_block_pos) = ecg_block(ecg_block_pos)/max_ecgblock;

                min_ecgblock = (-1)*min(ecg_block);
                ecg_block_neg = find(ecg_block < 0);
                ecg_block(ecg_block_neg) = ecg_block(ecg_block_neg)/min_ecgblock;

                rval = zeros(1, length(rlocs));
                for r=1:1:length(rlocs)

                    if(ecg_block(rlocs(r)) >= 0.74)
                        rval(r) = 2;
                    elseif(ecg_block(rlocs(r)) >= 0)
                        rval(r) = 1;
                    elseif(ecg_block(rlocs(r)) >= -0.74)
                        rval(r) = -1;
                    else
                        rval(r) = 0;
                    end
                end
                lead_telemetry.r_peak_classes = rval(:).';

                rval_diff = diff([rval(1) rval]);

                rzero_loc = find(rval_diff ~= 0);
                rzero_loc = [rzero_loc length(rval_diff)+1]; %#ok<AGROW>
                rzero_len = diff([1 rzero_loc]);
                rzero_ind = ones(1,length(rzero_len));

                for r = 2:1:length(rzero_ind)

                    rzero_ind(r) = rzero_len(r-1)+rzero_ind(r-1);
                end

                for r = 1:1:length(rzero_loc)-1

                    if((rval(rzero_loc(r)) - rval(rzero_loc(r)-1)) < 0)

                        rzero_len(r+1) = rzero_len(r+1)*(-1);
                    end
                end
                if(abs(rval(1)) == 1)
                    rzero_len(1) = rzero_len(1) * (-1);
                end
            end
            lead_telemetry.r_peak_class_run_lengths = rzero_len(:).';
            lead_telemetry.r_peak_class_run_starts = rzero_ind(:).';

            if(~isempty(vhconf_val))

                rr1 = zeros(1,num_seg);
                for ll1 =1:1:num_seg

                    if(predict_score(ll1,1) < -0.2)

                        if(ll1 == 1)
                            rr1(ll1) = rr1(ll1) + 1;
                        else
                            rr1(ll1) = rr1(ll1-1) + 1;
                        end
                    end
                end

                [a,b] = max(rr1);
                c = b-a+1;
                ll = ceil(c):ceil(b);
                lead_telemetry.score_run_count_max = a;
                lead_telemetry.score_run_start_index = c;
                lead_telemetry.score_run_end_index = b;

                vhconf_len= length(find(predict_score(ll,1) < -1.0));
                lead_telemetry.high_confidence_run_count = vhconf_len;

                med = floor(median(ll));
                st = ceil(med*.2*Fs);
                fi = ceil(st)+499;
                lead_telemetry.autocorr_window_samples = [st fi];
                ecg_temp1 = ecg_data1(st:fi);
                z1 = xcorr(ecg_temp1,'coeff');
                [pks,~] = findpeaks(z1,'MINPEAKDISTANCE',50,'MINPEAKHEIGHT',0);

                pks_desc = sort(pks,'descend');
                lead_telemetry.autocorr_peak_values = pks_desc(:).';


                if(length(pks)<=2)
                    lead_telemetry.suppressed_reason = 'insufficient_autocorr_peaks';
                    telemetry.leads(loop) = lead_telemetry;
                    break;
                end

                if((length(vhconf_val)/num_seg) > 0.74)

                    pred_result(1,loop) = 1;
                    lead_telemetry.high_confidence_ratio_triggered = true;
                    telemetry.leads(loop) = lead_telemetry;
                    break;
                end
                lead_telemetry.autocorr_second_peak = pks_desc(2);
                lead_telemetry.autocorr_or_confidence_run_passed = ...
                    (pks_desc(2) > 0.4) || (vhconf_len >= 10);
                if((pks_desc(2) > 0.4) || (vhconf_len >= 10))

                    for r=1:1:length(rzero_len)

                        if((rzero_len(r) <=-4 && (rzero_len(r)~=length(rval))) || (rzero_len(r) >= 4))

                            for s=1:1:abs(rzero_len(r)) - 3

                                st_s = abs(rzero_ind(r))+s-1;
                                fi_s = st_s + 3;

                                rblock = (rlocs(fi_s) - rlocs(st_s))/3;
                                rblock_bpm = (Fs/rblock)*60;
                                lead_telemetry.qr_qs_run_bpm_values(end + 1) = rblock_bpm;

                                if(rblock_bpm >=97)
                                    pred_result(1,loop) = 1;
                                    lead_telemetry.qr_qs_run_hr_triggered = true;
                                    telemetry.leads(loop) = lead_telemetry;
                                    break;
                                end
                            end
                        end
                        if(pred_result(1,loop) == 1)
                            telemetry.leads(loop) = lead_telemetry;
                            break;
                        end
                    end
                    if(pred_result(1,loop) == 1)
                        telemetry.leads(loop) = lead_telemetry;
                        break;
                    end
                end
            end
        end
        telemetry.leads(loop) = lead_telemetry;
    end

    result = pred_result(1,1) || pred_result(1,2);
    telemetry.result = logical(result);
end

function telemetry = empty_predict_vtch_telemetry()
telemetry = struct( ...
    'result', false, ...
    'leads', repmat(empty_lead_telemetry(0), 1, 2));
end

function lead = empty_lead_telemetry(lead_index)
lead = struct( ...
    'lead_index', lead_index, ...
    'num_segments', 0, ...
    'flat_flag', false, ...
    'svm_labels', [], ...
    'svm_score_column1', [], ...
    'positive_window_indices', [], ...
    'high_confidence_positive_indices', [], ...
    'high_confidence_ratio', NaN, ...
    'r_peak_indices', [], ...
    'r_peak_classes', [], ...
    'r_peak_class_run_lengths', [], ...
    'r_peak_class_run_starts', [], ...
    'score_run_count_max', 0, ...
    'score_run_start_index', NaN, ...
    'score_run_end_index', NaN, ...
    'high_confidence_run_count', 0, ...
    'autocorr_window_samples', [NaN NaN], ...
    'autocorr_peak_values', [], ...
    'autocorr_second_peak', NaN, ...
    'autocorr_or_confidence_run_passed', false, ...
    'qr_qs_run_bpm_values', [], ...
    'high_confidence_ratio_triggered', false, ...
    'qr_qs_run_hr_triggered', false, ...
    'suppressed_reason', '');
end
