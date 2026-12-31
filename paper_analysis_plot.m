function result = paper_analysis_plot(file,options)
% Plot both evidence streams from a run_peat detail file.
% PLOT_RULES_REF: plotting_rules.md | Data contract: specs/core/input_spec.md
arguments
    file (1,1) string {mustBeFile}
    options.ecg_duration_sec (1,1) double {mustBePositive,mustBeFinite} = 20 % Seconds of ECG before the decision horizon.
    options.decision_duration_sec (1,1) double {mustBePositive,mustBeFinite} = 10 % Highlight the last seconds of the saved decision interval.
    options.selected_leads (1,2) double {mustBePositive,mustBeInteger,mustBeFinite} = [1 2] % Display two distinct lead indices, keeping all leads in consensus.
    options.show_raw_ecg (1,1) logical = false % Overlay the original ECG.
    options.show_filtered_ecg (1,1) logical = true % Show filtered ECG.
    options.show_sample_markers (1,1) logical = true % Mark samples reaching the detector cutoff (M512 0.75, P2048 0.50).
    options.show_sample_scores (1,1) logical = false % Add continuous sample scores and their cutoff.
    options.show_beat_scores (1,1) logical = true % Show beat steps and their cutoff.
    options.show_beat_shading (1,1) logical = true % Shade high beats and sustained runs.
    options.show_beat_grid (1,1) logical = true % Draw beat boundaries.
    options.show_beat_indices (1,1) logical = true % Show original beat numbers above each panel.
    options.export_png (1,1) logical = false % Also write PNG copies of the interactive figures.
    options.png_resolution (1,1) double {mustBePositive,mustBeInteger,mustBeFinite} = 150 % PNG resolution in DPI.
    options.output_root (1,1) string = "results/figures" % Parent for dataset and record specific export directories.
end
setup_path();
loadData = load(file,'streams','wave','identity','labels','window');
streams = loadData.streams;
labels = loadData.labels;
wave = loadData.wave;
window = loadData.window;
assert(numel(unique(options.selected_leads))==2 && max(options.selected_leads)<=numel(wave.lead_names), ...
    'PEAT:Selection','Choose two distinct available ECG leads.');
assert(options.show_filtered_ecg || options.show_raw_ecg,'PEAT:Visibility','Enable an ECG trace.');
limits = [max(0,window(2)-options.ecg_duration_sec) window(2)];
highlight = [max(window(1),window(2)-options.decision_duration_sec) window(2)];
result.window = window;
result.evidence = [streams.presence];
result.streams = streams;
result.png = strings(0);
[~,stem] = fileparts(file);
for k = 1:2
    fig = detector_figure(loadData.identity,labels(k),wave,streams(k),limits,highlight,options);
    result.figures(k) = fig;
    if options.export_png
        folder = fullfile(options.output_root,stem);
        if ~isfolder(folder), mkdir(folder); end
        result.png(k) = fullfile(folder,labels(k)+"_"+options.ecg_duration_sec+"s.png");
        exportgraphics(fig,result.png(k),'Resolution',options.png_resolution);
    end
end
end

function fig = detector_figure(identity,label,w,s,limits,highlight,opt)
heading = sprintf('%s    /    %s   %s ≥ %.2f    /    Evidence = %d',identity,label,upper(s.reducer),s.cutoff,s.presence);
fig = figure('Name',label,'NumberTitle','off','Color','w','Units','pixels', ...
    'Position',[30 30 1340 850],'DefaultAxesFontSize',10, ...
    'DefaultTextInterpreter','none','DefaultAxesTickLabelInterpreter','none', ...
    'DefaultLegendInterpreter','none');
movegui(fig,'center');
layout = tiledlayout(fig,3,1,'TileSpacing','loose','Padding','compact');
title(layout,heading,'Interpreter','none','FontSize',15);
subtitle(layout,{sprintf('Highlighted interval  %g–%g s     |     M = %d consecutive beats     ·     K = %d supporting leads     ·     N = %d consensus beats',highlight,s.mkn),' '},'FontSize',11);
panels = gobjects(1,3);
visible = find(s.ends > limits(1) & s.starts < limits(2));
leads = opt.selected_leads;
names = upper(string(w.lead_names(leads)));
for j = 1:3
    ax = nexttile(layout);
    panels(j) = ax;
    hold(ax,'on');
    xlim(ax,limits);
    xregion(ax,highlight(1),highlight(2),'FaceColor',[.68 .84 1],'FaceAlpha',.22,'HandleVisibility','off');
    if j < 3
        plot_lead(ax,w,s,leads(j),names(j),visible,limits,opt);
    else
        plot_states(ax,s,leads,names,visible);
    end
    if opt.show_beat_grid && ~isempty(visible)
        boundaries = unique([s.starts(visible); s.ends(visible)]);
        grid_x = [boundaries'; boundaries'; NaN(size(boundaries'))];
        grid_y = repmat([ylim(ax) NaN]',1,numel(boundaries));
        line(ax,grid_x(:),grid_y(:),'Color',[.37 .44 .51 .25],'HandleVisibility','off');
    end
    xline(ax,highlight(1),'--','Color',[.15 .31 .49],'LineWidth',1.2,'HandleVisibility','off');
    if j == 3
        xlabel(ax,'Record time (s)');
    end
    set(ax,'TickDir','out','Box','off');
end
linkaxes(panels,'x');
drawnow;
if opt.show_beat_indices
    for ax = panels
        addlistener(ax,'XLim','PostSet',@(~,~) beat_labels(ax,s.starts,s.ends,s.ids));
        beat_labels(ax,s.starts,s.ends,s.ids);
    end
end
xlabel(layout,'Pale green = below criterion     ·     Red = high / qualified     ·     Support counts all eligible leads     ·     Blank = outside completed beats','FontSize',10);
end

function plot_lead(ax,w,s,j,name,visible,limits,opt)
blue = [0 .447 .741];
red = [.85 .35 .35];
time = (0:size(w.filtered_waveform,1)-1)'/w.Fs_save;
keep = time >= limits(1) & time <= limits(2);
trace = [w.raw_waveform(keep,j),w.filtered_waveform(keep,j)];
scale = std(trace,0,1,'omitnan');
scale(scale == 0) = 1;
trace = (trace-mean(trace,1,'omitnan'))./scale;
if opt.show_beat_shading
    % Batch the intervals so full-record views need only two graphics calls.
    high = s.states.raw_anomalous_mask_by_lead(visible,j);
    qualified = s.states.sustained_candidate_mask_by_lead(visible,j);
    for sustained = [false true]
        beats = visible(high & (qualified == sustained));
        if ~isempty(beats)
            xregion(ax,s.starts(beats),s.ends(beats),'FaceColor',red, ...
                'FaceAlpha',.14 + .21*sustained,'HandleVisibility','off');
        end
    end
end
if opt.show_raw_ecg
    plot(ax,time(keep),trace(:,1),'Color',[.55 .57 .6],'DisplayName','Raw');
end
if opt.show_filtered_ecg
    plot(ax,time(keep),trace(:,2),'Color',blue,'LineWidth',1.1,'DisplayName','Filtered');
end
t = s.source.alignment_by_lead{j}.time_sec(:);
scores = s.source.values_by_lead{j}(:);
if opt.show_sample_markers
    hit = t >= limits(1) & t < limits(2) & scores >= s.cutoff;
    y = interp1(time(keep),trace(:,1+opt.show_filtered_ecg),t(hit));
    scatter(ax,t(hit),y,15,red,'filled','DisplayName',sprintf('Sample ≥ %.2f',s.cutoff));
end
ylabel(ax,name + "   ECG (SD)",'FontWeight','bold');
bounds = ylim(ax);
ylim(ax,[bounds(1) bounds(2)+.3*diff(bounds)]);
if opt.show_beat_scores || opt.show_sample_scores
    yyaxis(ax,'right');
    hold(ax,'on');
    ax.YColor = [.27 .24 .38];
    if opt.show_sample_scores
        plot(ax,t,scores,'Color',[.35 .70 .45],'DisplayName','Sample score');
    end
    if opt.show_beat_scores
        left = s.starts(visible)';
        right = s.ends(visible)';
        x = reshape([left;right],[],1);
        plot(ax,x,repelem(s.beats(visible,j),2),'Color',[.4 .18 .57], ...
            'LineWidth',1.5,'DisplayName','Beat score');
    end
    yline(ax,s.cutoff,':k','LineWidth',2,'DisplayName',sprintf('Cutoff %.2f',s.cutoff));
    ylim(ax,[-.04 1.32]);
    yticks(ax,0:.25:1);
    ylabel(ax,'Anomaly score');
    yyaxis(ax,'left');
end
legend(ax,'Location','northeast','Orientation','horizontal','Box','off','FontSize',9);
end

function plot_states(ax,s,leads,names,visible)
c = s.states;
values = [c.raw_anomalous_mask_by_lead(:,leads) c.sustained_candidate_mask_by_lead(:,leads) ...
    c.lead_support_count c.consensus_candidate_mask c.confirmed_anomalous_beat_mask];
rows = [names(1)+" raw",names(2)+" raw",names(1)+" sustained",names(2)+" sustained", ...
    "Support ("+c.eligible_lead_count+" leads)","K ≥ "+s.mkn(2),"N ≥ "+s.mkn(3)+" confirmed"];
set(ax,'YDir','reverse','YLim',[.5 7.5],'YTick',1:7,'YTickLabel',rows,'TickLength',[0 0]);
for row = 1:7
    v = values(visible,row);
    colors = repmat([.85 .93 .87],numel(visible),1);
    colors(v > 0,:) = repmat([.85 .35 .35],nnz(v > 0),1);
    if row == 5
        colors(v == 1,:) = repmat([1 .83 .53],nnz(v == 1),1);
    end
    left = s.starts(visible)';
    right = s.ends(visible)';
    patch(ax,[left;right;right;left],(row+[-.5;-.5;.5;.5])*ones(size(left)), ...
        reshape(colors,1,[],3),'FaceColor','flat','EdgeColor','w','FaceAlpha',.87);
end
support = c.lead_support_count(visible);
addlistener(ax,'XLim','PostSet',@(~,~) support_labels(ax,left,right,support));
support_labels(ax,left,right,support);
end

function support_labels(ax,left,right,support)
% Keep the colored cells when individual counts would overlap at full scale.
delete(findobj(ax,'Tag','paper_support'));
limits = xlim(ax);
position = getpixelposition(ax);
width = min(right,limits(2))-max(left,limits(1));
visible = width*position(3)/diff(limits) >= 12;
if any(visible)
    centers = max(left(visible),limits(1))+width(visible)/2;
    text(ax,centers,5*ones(size(centers)),string(support(visible)),'HorizontalAlignment','center', ...
        'FontWeight','bold','Clipping','on','Tag','paper_support');
end
end

function beat_labels(ax,starts,ends,ids)
delete(findobj(ax,'Tag','paper_beat_id'));
limits = xlim(ax);
position = getpixelposition(ax);
spacing = 19/max(1,position(3));
last = -Inf;
for b = find(ends > limits(1) & starts < limits(2))'
    center = (max(limits(1),starts(b))+min(limits(2),ends(b)))/2;
    x = (center-limits(1))/diff(limits);
    if x-last >= spacing
        text(ax,x,1.045,string(ids(b)),'Units','normalized','HorizontalAlignment','center', ...
            'Color',[.23 .3 .4],'FontSize',8,'Tag','paper_beat_id');
        last = x;
    end
end
end
