using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Management.Automation;
using System.Management.Automation.Host;
using System.Security;

public sealed class PurviewConfirmationTestHost : PSHost
{
    private readonly ConfirmationUI ui;

    public PurviewConfirmationTestHost(string command, int choice)
    {
        ui = new ConfirmationUI(command, choice);
    }

    public int PromptCount => ui.PromptCount;
    public override Guid InstanceId { get; } = Guid.NewGuid();
    public override string Name => nameof(PurviewConfirmationTestHost);
    public override Version Version => new Version(1, 0);
    public override CultureInfo CurrentCulture => CultureInfo.InvariantCulture;
    public override CultureInfo CurrentUICulture => CultureInfo.InvariantCulture;
    public override PSHostUserInterface UI => ui;
    public override void SetShouldExit(int exitCode) => throw new NotSupportedException();
    public override void EnterNestedPrompt() => throw new NotSupportedException();
    public override void ExitNestedPrompt() => throw new NotSupportedException();
    public override void NotifyBeginApplication() { }
    public override void NotifyEndApplication() { }

    private sealed class ConfirmationUI : PSHostUserInterface
    {
        private readonly string command;
        private readonly int choice;
        public int PromptCount { get; private set; }

        public ConfirmationUI(string command, int choice)
        {
            this.command = command;
            this.choice = choice;
        }

        public override int PromptForChoice(string caption, string message,
            Collection<ChoiceDescription> choices, int defaultChoice)
        {
            PromptCount++;
            if (!string.IsNullOrEmpty(command))
            {
                using (var nested = PowerShell.Create(RunspaceMode.CurrentRunspace))
                {
                    nested.AddScript(command).Invoke();
                    if (nested.HadErrors)
                    {
                        throw new InvalidOperationException("The synthetic confirmation callback failed.");
                    }
                }
            }
            return choice;
        }

        public override PSHostRawUserInterface RawUI => null;
        public override Dictionary<string, PSObject> Prompt(string caption, string message,
            Collection<FieldDescription> descriptions) => throw new NotSupportedException();
        public override PSCredential PromptForCredential(string caption, string message,
            string userName, string targetName) => throw new NotSupportedException();
        public override PSCredential PromptForCredential(string caption, string message,
            string userName, string targetName, PSCredentialTypes allowedCredentialTypes,
            PSCredentialUIOptions options) => throw new NotSupportedException();
        public override string ReadLine() => throw new NotSupportedException();
        public override SecureString ReadLineAsSecureString() => throw new NotSupportedException();
        public override void Write(string value) { }
        public override void Write(ConsoleColor foregroundColor, ConsoleColor backgroundColor, string value) { }
        public override void WriteLine(string value) { }
        public override void WriteErrorLine(string value) { }
        public override void WriteDebugLine(string message) { }
        public override void WriteProgress(long sourceId, ProgressRecord record) { }
        public override void WriteVerboseLine(string message) { }
        public override void WriteWarningLine(string message) { }
    }
}
