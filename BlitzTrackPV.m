%% BLITZTRACK PV
% Closed-loop PV MPPT with averaged boost converter
% Controllers: Fixed Duty, Perturb & Observe (P&O), Incremental Conductance
% Tests: irradiance step, temperature step, load step
% MATLAB base functions only; no Simulink model is required for this first stage.
%
% IMPORTANT:
% This is an averaged, educational PV/converter model, not a switching-level
% hardware-certified model. Validate parameters and numerical stability before
% using results in a report. Do not claim measured/hardware results from simulation.
%
% NOTE: save this file exactly as BlitzTrackPV.m (no spaces or "(1)" in the name),
% otherwise MATLAB cannot run it by name and the Simulink generator cannot find it.

% Keep workspace variables available when this script is called by the Simulink generator.
clc; close all;

%% 1. PROJECT CONFIGURATION
cfg.Tsim       = 1.20;       % simulation time (s)
cfg.dt         = 2e-5;       % integration step (s)
cfg.Tctrl      = 1e-3;       % MPPT update period (s)
cfg.fs         = 1/cfg.Tctrl;% controller update frequency (Hz)
cfg.Voc25      = 37.3;       % approximate open-circuit voltage at 25 C (V)
cfg.Isc25      = 8.5;        % approximate short-circuit current at 1000 W/m^2 (A)
cfg.nShape     = 13.5;       % empirical PV curve shape factor
cfg.alphaI     = 5e-4;       % relative Isc temperature coefficient (1/C)
cfg.betaVoc    = -0.08;      % approximate Voc coefficient (V/C)
cfg.L          = 1e-3;       % boost inductor (H)
cfg.Cpv        = 2e-3;       % PV-side capacitor (F)
cfg.Cout       = 2e-3;       % output capacitor (F)
cfg.Rinitial   = 30;         % initial load resistance (ohm)
cfg.Rafter     = 22;         % load after load-step test (ohm)
cfg.Dmin       = 0.08;       % minimum duty cycle
cfg.Dmax       = 0.80;       % maximum duty cycle
cfg.Dinitial   = 0.42;       % starting duty cycle
cfg.Dfixed     = 0.42;       % fixed-duty baseline
cfg.dD         = 0.002;      % duty perturbation for P&O
cfg.dDinc      = 0.0015;     % duty change for IncCond
cfg.tolV       = 1e-4;       % voltage difference tolerance for IncCond
cfg.tolCond    = 2e-3;       % conductance tolerance (A/V)
cfg.Vpv0       = 30;         % initial PV voltage (V)
cfg.IL0        = 2;          % initial inductor current (A)
cfg.Vout0      = 55;         % initial output voltage (V)
cfg.stateWarning = true;     % warn if numerical state limits are reached
cfg.tStartup   = 0.10;       % start-up time excluded from metrics (s)

% The controller period must be a whole number of integration steps,
% otherwise MPPT updates would not occur at a uniform interval.
nCtrl = cfg.Tctrl/cfg.dt;
assert(abs(nCtrl - round(nCtrl)) < 1e-9, ...
    'BlitzTrackPV:StepMismatch', 'cfg.Tctrl must be an integer multiple of cfg.dt.');

% The maximum-power point of this simplified curve can be calculated
% analytically. This lets us compare tracked power against a model reference.
xMPP = (1/(cfg.nShape + 1))^(1/cfg.nShape);
fprintf('BlitzTrack PV | averaged converter model\n');
fprintf('Approximate MPP voltage at STC: %.2f V\n', xMPP*cfg.Voc25);
fprintf('Approximate MPP power at STC: %.1f W\n\n', ...
    pvPower(xMPP*cfg.Voc25, 1000, 25, cfg));

%% 2. DEFINE THREE REPEATABLE TEST SCENARIOS
scenarioNames = {'Irradiance step', 'Temperature step', 'Load step'};
controllerNames = {'Fixed duty', 'P&O MPPT', 'Incremental Conductance'};

% Preallocate the results structure. Field names MUST match the struct
% returned by simulateCase, or the assignment below errors out.
results = repmat(struct( ...
    't', [], ...
    'Vpv', [], ...
    'Ipv', [], ...
    'Ppv', [], ...
    'IL', [], ...
    'Vout', [], ...
    'D', [], ...
    'G', [], ...
    'T', [], ...
    'Rload', [], ...
    'Pmpp', [], ...
    'trackingError', [], ...
    'energyEfficiency', [], ...
    'meanTrackingError', [], ...
    'peakTrackingError', [], ...
    'stateLimitReached', []), ...
    numel(scenarioNames), numel(controllerNames));

for s = 1:numel(scenarioNames)
    fprintf('Running scenario: %s\n', scenarioNames{s});
    for c = 1:numel(controllerNames)
        results(s,c) = simulateCase(cfg, s, c);
    end
end

%% 3. PRINT PERFORMANCE TABLE
Scenario = strings(0,1);
Controller = strings(0,1);
EnergyEfficiency_percent = [];
MeanTrackingError_percent = [];
MeanPVPower_W = [];
MeanOutputVoltage_V = [];
DutyMin = [];
DutyMax = [];
PeakTrackingError_percent = [];

for s = 1:numel(scenarioNames)
    for c = 1:numel(controllerNames)
        r = results(s,c);
        Scenario(end+1,1) = string(scenarioNames{s}); %#ok<SAGROW>
        Controller(end+1,1) = string(controllerNames{c}); %#ok<SAGROW>
        EnergyEfficiency_percent(end+1,1) = r.energyEfficiency; %#ok<SAGROW>
        MeanTrackingError_percent(end+1,1) = r.meanTrackingError; %#ok<SAGROW>
        MeanPVPower_W(end+1,1) = mean(r.Ppv); %#ok<SAGROW>
        MeanOutputVoltage_V(end+1,1) = mean(r.Vout); %#ok<SAGROW>
        DutyMin(end+1,1) = min(r.D); %#ok<SAGROW>
        DutyMax(end+1,1) = max(r.D); %#ok<SAGROW>
        PeakTrackingError_percent(end+1,1) = r.peakTrackingError; %#ok<SAGROW>
    end
end

Summary = table(Scenario, Controller, EnergyEfficiency_percent, ...
    MeanTrackingError_percent, MeanPVPower_W, MeanOutputVoltage_V, ...
    DutyMin, DutyMax, PeakTrackingError_percent);
disp(' ');
disp('BLITZTRACK PV PERFORMANCE SUMMARY');
disp(Summary);
writetable(Summary, 'BlitzTrackPV_PerformanceSummary.csv');

%% 4. PLOT RESULTS FOR EACH TEST
for s = 1:numel(scenarioNames)
    fig = figure('Name', scenarioNames{s}, 'Color', 'w', ...
        'Position', [100 80 1100 780]);

    subplot(3,2,1); hold on; grid on;
    for c = 1:numel(controllerNames)
        r = results(s,c);
        plot(r.t, r.Vpv, 'LineWidth', 1.1, 'DisplayName', controllerNames{c});
    end
    ylabel('V_{PV} (V)'); xlabel('Time (s)');
    title([scenarioNames{s} ': PV voltage']); legend('Location','best');

    subplot(3,2,2); hold on; grid on;
    for c = 1:numel(controllerNames)
        r = results(s,c);
        plot(r.t, r.Ppv, 'LineWidth', 1.1, 'DisplayName', controllerNames{c});
    end
    % The MPP reference is identical for all controllers within a scenario.
    plot(results(s,1).t, results(s,1).Pmpp, 'k--', 'LineWidth', 1.4, ...
        'DisplayName', 'Model MPP reference');
    ylabel('Power (W)'); xlabel('Time (s)');
    title('Extracted PV power'); legend('Location','best');

    subplot(3,2,3); hold on; grid on;
    for c = 1:numel(controllerNames)
        r = results(s,c);
        plot(r.t, r.Ipv, 'LineWidth', 1.1, 'DisplayName', controllerNames{c});
    end
    ylabel('I_{PV} (A)'); xlabel('Time (s)');
    title('PV current'); legend('Location','best');

    subplot(3,2,4); hold on; grid on;
    for c = 1:numel(controllerNames)
        r = results(s,c);
        plot(r.t, r.D, 'LineWidth', 1.1, 'DisplayName', controllerNames{c});
    end
    ylabel('Duty cycle'); xlabel('Time (s)');
    title('Controller output'); legend('Location','best');

    subplot(3,2,5); hold on; grid on;
    for c = 1:numel(controllerNames)
        r = results(s,c);
        plot(r.t, r.Vout, 'LineWidth', 1.1, 'DisplayName', controllerNames{c});
    end
    ylabel('V_{out} (V)'); xlabel('Time (s)');
    title('Boost output voltage'); legend('Location','best');

    subplot(3,2,6); hold on; grid on;
    for c = 1:numel(controllerNames)
        r = results(s,c);
        plot(r.t, 100*r.trackingError, 'LineWidth', 1.1, ...
            'DisplayName', controllerNames{c});
    end
    ylabel('Tracking error (%)'); xlabel('Time (s)');
    title('Instantaneous MPPT tracking error'); legend('Location','best');

    sgtitle(['BlitzTrack PV | ' scenarioNames{s}]);
    fileName = ['BlitzTrackPV_' strrep(scenarioNames{s}, ' ', '_') '.png'];
    exportgraphics(fig, fileName, 'Resolution', 180);
end

%% 5. EXPORT TIME-SERIES DATA
% Export all controller data to a MAT file for report writing or further plots.
save('BlitzTrackPV_AllSimulationData.mat', 'cfg', 'results', ...
    'scenarioNames', 'controllerNames', 'Summary');
fprintf('\nFinished. Exported CSV summary, MAT data and three PNG figures.\n');
fprintf('Check all plots for oscillation, saturation and tracking before reporting.\n');

%% LOCAL FUNCTIONS
function out = simulateCase(cfg, scenarioID, controllerID)
    dt = cfg.dt;
    t = (0:dt:cfg.Tsim)';
    N = numel(t);

    Vpv = zeros(N,1); Ipv = zeros(N,1); Ppv = zeros(N,1);
    IL = zeros(N,1); Vout = zeros(N,1); Dlog = zeros(N,1);
    Glog = zeros(N,1); Tlog = zeros(N,1); Rlog = zeros(N,1);
    Pmpp = zeros(N,1); trackingError = zeros(N,1);
    saturated = false(N,1);          % FIX: was never preallocated

    VpvMax = 1.05*(cfg.Voc25 + 5);   % numerical state limits
    ILMax  = 40;
    VoutMax = 250;

    Vpv(1) = cfg.Vpv0;
    IL(1) = cfg.IL0;
    Vout(1) = cfg.Vout0;
    D = cfg.Dinitial;
    Dprev = D;
    Vprev = Vpv(1);
    Iprev = 0;                       % set on first controller update
    Pprev = 0;
    lastUpdate = -inf;

    for k = 1:N-1
        tk = t(k);
        [G, Tc, Rload] = environmentAtTime(tk, scenarioID, cfg);

        % Simplified nonlinear PV current model, clipped to physical bounds.
        Ipv(k) = pvCurrent(Vpv(k), G, Tc, cfg);
        Ppv(k) = Vpv(k)*Ipv(k);
        Pmpp(k) = theoreticalMPP(G, Tc, cfg);
        trackingError(k) = max(0, (Pmpp(k)-Ppv(k))/max(Pmpp(k),eps));

        % Update MPPT at the controller sample interval. A boost converter's
        % PV voltage generally falls as duty rises, so the duty direction is
        % opposite to the desired PV-voltage direction.
        if tk - lastUpdate >= cfg.Tctrl - dt/2
            if controllerID == 1
                % Baseline: duty cycle never adapts.
                D = cfg.Dfixed;

            elseif controllerID == 2
                % Perturb & Observe implemented in duty-cycle space.
                % If power fell after the previous perturbation, reverse direction.
                if k == 1
                    direction = -1;
                else
                    dP = Ppv(k) - Pprev;
                    dDlast = D - Dprev;
                    if dP < 0
                        direction = -sign(dDlast);
                    else
                        direction = sign(dDlast);
                    end
                    if direction == 0
                        direction = -1;
                    end
                end
                Dprev = D;
                D = D + direction*cfg.dD;

            else
                % Incremental Conductance: at MPP, dI/dV = -I/V.
                % FIX: dI uses the previously MEASURED current (Iprev), not a
                % model re-evaluation at the old voltage under the new
                % irradiance, which is not available to a real controller.
                if k == 1
                    Vprev = Vpv(k);
                    Iprev = Ipv(k);
                end
                dV = Vpv(k) - Vprev;
                dI = Ipv(k) - Iprev;
                if abs(dV) <= cfg.tolV
                    if abs(dI) <= cfg.tolCond
                        % Close to MPP: hold duty.
                    elseif dI > 0
                        % Irradiance rose: move toward higher PV voltage (lower duty).
                        D = D - cfg.dDinc;
                    else
                        D = D + cfg.dDinc;
                    end
                else
                    incCond = dI/dV + Ipv(k)/max(Vpv(k),1e-6);
                    if incCond > cfg.tolCond
                        D = D - cfg.dDinc;   % left of MPP: raise V
                    elseif incCond < -cfg.tolCond
                        D = D + cfg.dDinc;   % right of MPP: lower V
                    end
                end
                Vprev = Vpv(k);
                Iprev = Ipv(k);
            end
            D = min(max(D, cfg.Dmin), cfg.Dmax);
            Pprev = Ppv(k);
            lastUpdate = tk;
        end

        % Averaged boost-converter differential equations:
        % L*dIL/dt = Vpv - (1-D)*Vout
        % Cpv*dVpv/dt = Ipv - IL
        % Cout*dVout/dt = (1-D)*IL - Vout/Rload
        %
        % FIX: semi-implicit (symplectic) Euler. The inductor current is
        % advanced first and the new value is used in the capacitor updates.
        % Plain forward Euler adds negative damping to LC oscillators and can
        % slowly grow when the PV curve is flat (low dynamic conductance).
        ILnew = IL(k) + dt*(Vpv(k) - (1-D)*Vout(k))/cfg.L;
        ILnew = min(max(ILnew, 0), ILMax);
        Vpvnew = Vpv(k) + dt*(Ipv(k) - ILnew)/cfg.Cpv;
        Voutnew = Vout(k) + dt*((1-D)*ILnew - Vout(k)/Rload)/cfg.Cout;

        IL(k+1) = ILnew;
        Vpv(k+1) = min(max(Vpvnew, 0), VpvMax);
        Vout(k+1) = min(max(Voutnew, 0), VoutMax);

        saturated(k) = Vpvnew >= VpvMax || ILnew >= ILMax || Voutnew >= VoutMax;

        Dlog(k) = D;
        Glog(k) = G;
        Tlog(k) = Tc;
        Rlog(k) = Rload;
    end

    % Fill final sample.
    [Glog(N), Tlog(N), Rlog(N)] = environmentAtTime(t(N), scenarioID, cfg);
    Ipv(N) = pvCurrent(Vpv(N), Glog(N), Tlog(N), cfg);
    Ppv(N) = Vpv(N)*Ipv(N);
    Pmpp(N) = theoreticalMPP(Glog(N), Tlog(N), cfg);
    trackingError(N) = max(0, (Pmpp(N)-Ppv(N))/max(Pmpp(N),eps));
    Dlog(N) = Dlog(N-1);
    saturated(N) = saturated(N-1);
    if cfg.stateWarning && any(saturated)
        warning('BlitzTrackPV:StateLimitReached', ...
            'State limit reached in scenario %d/controller %d. Treat these results as numerically limited, not validated.', ...
            scenarioID, controllerID);
    end

    % Ignore start-up transient when calculating aggregate tracking metrics.
    idx = t >= cfg.tStartup;
    energyEfficiency = 100*trapz(t(idx), Ppv(idx)) / ...
        max(trapz(t(idx), Pmpp(idx)), eps);
    meanTrackingError = 100*mean(trackingError(idx));
    peakTrackingError = 100*max(trackingError(idx));

    out.t = t; out.Vpv = Vpv; out.Ipv = Ipv; out.Ppv = Ppv;
    out.IL = IL; out.Vout = Vout; out.D = Dlog;
    out.G = Glog; out.T = Tlog; out.Rload = Rlog;
    out.Pmpp = Pmpp; out.trackingError = trackingError;
    out.energyEfficiency = energyEfficiency;
    out.meanTrackingError = meanTrackingError;
    out.peakTrackingError = peakTrackingError;
    out.stateLimitReached = any(saturated);
end

function [G, Tc, Rload] = environmentAtTime(t, scenarioID, cfg)
    G = 1000; Tc = 25; Rload = cfg.Rinitial;
    switch scenarioID
        case 1 % Irradiance disturbance
            if t >= 0.40
                G = 650;
            end
        case 2 % Cell temperature disturbance
            if t >= 0.40
                Tc = 45;
            end
        case 3 % Load disturbance
            if t >= 0.40
                Rload = cfg.Rafter;
            end
    end
end

function I = pvCurrent(V, G, Tc, cfg)
    % Empirical one-diode-shaped approximation for project-level studies.
    % This is an empirical curve, not a manufacturer-parameterized single-diode model.
    % The MPP reference below is derived for this same curve, not for hardware.
    Isc = cfg.Isc25*(G/1000)*(1 + cfg.alphaI*(Tc-25));
    Voc = max(5, cfg.Voc25 + cfg.betaVoc*(Tc-25) + ...
        1.2*log(max(G,1)/1000));
    x = min(max(V/Voc,0),1.2);
    I = Isc*(1 - x^cfg.nShape);
    I = min(max(I,0),1.2*Isc);
end

function P = pvPower(V, G, Tc, cfg)
    P = V*pvCurrent(V, G, Tc, cfg);
end

function Pmpp = theoreticalMPP(G, Tc, cfg)
    Isc = cfg.Isc25*(G/1000)*(1 + cfg.alphaI*(Tc-25));
    Voc = max(5, cfg.Voc25 + cfg.betaVoc*(Tc-25) + ...
        1.2*log(max(G,1)/1000));
    x = (1/(cfg.nShape+1))^(1/cfg.nShape);
    Vmpp = x*Voc;
    Impp = Isc*(1-x^cfg.nShape);
    Pmpp = max(Vmpp*Impp, 0);
end
